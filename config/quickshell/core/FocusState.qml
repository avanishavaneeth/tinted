// FocusState.qml - the Pomodoro engine and the bridge to scripts/focusctl.py.
//
// A singleton, so the timer keeps running while the Focus hub is closed. Time is measured
// against a wall-clock end time (not by counting ticks), so it stays exact if the shell stalls.
//
//   Presets   25/5 (classic), 50/10 (deep work), flow (count up, you decide when to stop).
//             The steppers on the timer page change the lengths; the preset only seeds them.
//   Logging   every focus stretch of a minute or more is written to the session log when it
//             ends, is skipped or is reset, which is what the Stats page reads.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Singleton {
    id: root

    readonly property string dir: Quickshell.shellDir ? Quickshell.shellDir
                                  : (Quickshell.env("HOME") + "/.config/quickshell")
    readonly property string script: dir + "/scripts/focusctl.py"

    // ---- settings of the current round --------------------------------------------
    readonly property var presets: [
        { id: "25/5",  label: "25 / 5",  focus: 25, short: 5,  long: 15, every: 4, flow: false },
        { id: "50/10", label: "50 / 10", focus: 50, short: 10, long: 30, every: 3, flow: false },
        { id: "flow",  label: "Flow",    focus: 25, short: 5,  long: 15, every: 4, flow: true }
    ]
    property string preset: "25/5"
    property int focusMin: 25
    property int shortMin: 5
    property int longMin: 15
    property int every: 4                 // focus stretches before the long break
    property bool flow: false
    property bool autoNext: true          // start the next stretch by itself
    property string label: ""             // what you are working on, saved with the session

    // ---- live state ------------------------------------------------------------------
    property string phase: "focus"        // focus | short | long
    property bool running: false
    property real endsAt: 0               // ms since epoch while running (counting down)
    property real startedAt: 0            // ms since epoch while running (flow: counting up)
    property real pausedLeft: -1          // seconds left while paused (-1 = untouched)
    property real pausedElapsed: 0        // seconds already spent in this phase while paused
    property int done: 0                  // focus stretches finished in this round
    property real now: Date.now()

    readonly property bool isFocus: phase === "focus"
    readonly property int phaseSeconds: phase === "focus" ? focusMin * 60 : (phase === "short" ? shortMin * 60 : longMin * 60)
    readonly property real elapsed: flow && isFocus
        ? (running ? pausedElapsed + (now - startedAt) / 1000 : pausedElapsed)
        : Math.max(0, phaseSeconds - left)
    readonly property real left: flow && isFocus ? 0
        : (running ? Math.max(0, (endsAt - now) / 1000) : (pausedLeft >= 0 ? pausedLeft : phaseSeconds))
    readonly property real progress: flow && isFocus ? (elapsed % 3600) / 3600
        : (phaseSeconds > 0 ? Math.min(1, elapsed / phaseSeconds) : 0)
    readonly property bool untouched: !running && elapsed < 1 && pausedLeft < 0
    readonly property string phaseLabel: phase === "focus" ? (flow ? "Flow" : "Focus") : (phase === "short" ? "Short break" : "Long break")

    function clock(secs) {
        const s = Math.max(0, Math.round(secs))
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
        const mm = m < 10 ? "0" + m : "" + m, ss = r < 10 ? "0" + r : "" + r
        return h > 0 ? h + ":" + mm + ":" + ss : mm + ":" + ss
    }
    readonly property string display: clock(flow && isFocus ? elapsed : left)

    Timer {
        interval: 250
        running: root.running
        repeat: true
        onTriggered: {
            root.now = Date.now()
            if (!root.flow || !root.isFocus) { if (root.left <= 0) root.finishPhase(true) }
        }
    }

    // ---- presets and lengths ----------------------------------------------------------
    function usePreset(id) {
        for (let i = 0; i < presets.length; i++) {
            const p = presets[i]
            if (p.id !== id) continue
            if (running || !untouched) stopAndLog()
            preset = p.id; focusMin = p.focus; shortMin = p.short; longMin = p.long; every = p.every; flow = p.flow
            phase = "focus"; done = 0; pausedLeft = -1; pausedElapsed = 0
            return
        }
    }
    function adjust(which, delta) {
        if (running) return
        if (which === "focus") focusMin = Math.max(5, Math.min(180, focusMin + delta))
        else if (which === "short") shortMin = Math.max(1, Math.min(60, shortMin + delta))
        else if (which === "long") longMin = Math.max(5, Math.min(90, longMin + delta))
        if (untouched) pausedLeft = -1
    }

    // ---- controls ---------------------------------------------------------------------
    function start() {
        if (running) return
        now = Date.now()
        if (flow && isFocus) {
            startedAt = now
        } else {
            endsAt = now + (pausedLeft >= 0 ? pausedLeft : phaseSeconds) * 1000
        }
        running = true
        pausedLeft = -1
    }
    function pause() {
        if (!running) return
        now = Date.now()
        if (flow && isFocus) pausedElapsed += (now - startedAt) / 1000
        else pausedLeft = Math.max(1, (endsAt - now) / 1000)
        running = false
    }
    function toggle() { if (running) pause(); else start() }

    // End the current stretch and log it. `natural` = the countdown ran out.
    function finishPhase(natural) {
        now = Date.now()
        const wasFocus = isFocus
        const secs = Math.round(elapsed)
        running = false
        if (wasFocus) {
            if (natural || secs >= 60) logSession("focus", natural ? phaseSeconds : secs)   // a skipped stretch under a minute is not logged
            if (natural || (flow && secs >= 60)) done += 1
        } else if (natural) {
            logSession("break", phaseSeconds)
        }
        // next phase
        if (wasFocus) phase = (done > 0 && done % every === 0) ? "long" : "short"
        else phase = "focus"
        pausedLeft = -1; pausedElapsed = 0
        if (natural) {
            notify(wasFocus ? "Focus complete" : "Break over",
                   wasFocus ? ("Take " + (phase === "long" ? longMin : shortMin) + " minutes. You did " + Math.round(secs / 60) + " minutes of focus.")
                            : "Ready for the next stretch.")
            if (autoNext) start()
        }
        refreshStats()
    }
    function skip() { finishPhase(false) }

    // Stop without moving on (reset / preset change): logs what was done so far.
    function stopAndLog() {
        const secs = Math.round(elapsed)
        if (isFocus && secs >= 60) logSession("focus", secs)
        running = false; pausedLeft = -1; pausedElapsed = 0
    }
    function reset() {
        stopAndLog()
        phase = "focus"; done = 0
        refreshStats()
    }

    function notify(title, body) {
        Quickshell.execDetached(["notify-send", "-a", "Focus", "-i", "alarm-symbolic", title, body])
    }

    // ---- backend bridge ---------------------------------------------------------------
    Component {
        id: jobC
        Process {
            id: p
            property var done: null
            stdout: StdioCollector {
                onStreamFinished: {
                    let d = { ok: false, error: "no answer from focusctl.py" }
                    try { d = JSON.parse(text) } catch (e) { }
                    if (p.done) p.done(d)
                    Qt.callLater(p.destroy)
                }
            }
        }
    }
    // run(["note-add", "text"], d => ...)  ->  callback gets the parsed JSON
    function run(args, cb) {
        const p = jobC.createObject(root, { command: ["python3", root.script].concat(args), done: cb || null })
        p.running = true
    }

    property var stats: null
    property bool statsLoading: false
    function refreshStats() {
        statsLoading = true
        run(["stats"], d => { root.statsLoading = false; if (d && d.ok) root.stats = d })
    }
    function logSession(kind, seconds) {
        if (seconds < 5) return
        run(["log", "--kind", kind, "--seconds", String(Math.round(seconds)), "--label", label, "--preset", preset],
            d => root.refreshStats())
    }

    Component.onCompleted: refreshStats()
}
