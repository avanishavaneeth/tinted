// RiceSettings.qml - the shell's switchboard.
//
// READ side:  settings.json is watched; RiceSettings.on("stage") says whether a component
//             should be loaded (shell.qml gates every panel with it). Missing file = all on.
// WRITE side: nothing here writes the file. Every change goes through scripts/ricectl.py,
//             which validates, backs up and applies it (Hyprland, services).
//             That keeps the menu and the terminal on one code path:
//                 python3 ~/.config/quickshell/scripts/ricectl.py status
//
// Responsiveness model (what makes the menu feel instant):
//   * Optimistic: every verb patches the cached value first, so switches and sliders move
//     immediately; ricectl then confirms in the background. A refused change snaps back.
//   * Coalescing: while a slider is dragged only the newest value per setting is queued.
//   * Quiet polling: a status refresh only touches a slice (hypr, bar, ...) when that slice
//     actually changed, so lists never rebuild (and never flicker) for nothing.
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
    readonly property string script: dir + "/scripts/ricectl.py"

    // { stage: false, ... } straight from settings.json; absent key = enabled
    property var components: ({})

    // ---- last `ricectl.py status`, one property per slice -------------------------
    property var comps: []            // [{id,label,desc,protected,enabled}]
    property var svcs: []             // [{id,label,desc,enabled,running}]
    property var hypr: []             // [{key,type,min,max,step,label,group,value,overridden}]
    property var ctl: ({})            // {brightness,volume,muted,mic,micMuted}
    property var displays: []         // [{name,w,h,rr,scale,...}]
    // Wallpaper transition settings (read/written via transition.json next to wallpaper state)
    property string transitionMode: "cycle"
    property string transitionType: ""
    property real transitionDuration: 1.5
    property int transitionFps: 60
    // Stable id lists: delegates are built once and look their data up by id, so a value
    // change never destroys the row (or the slider) the user is touching.
    property var compIds: []
    property var svcIds: []
    property var hyprKeys: ({ Layout: [], Windows: [], Effects: [] })

    property string error: ""
    property bool busy: false         // a change is being applied
    property bool saved: false        // a change just landed (drives the "Saved" pill)
    property bool loaded: false       // first status has arrived

    // every hl.bind in keybindings.lua (loaded only while the Keybinds page is open)
    property var keybinds: []
    property bool keybindsWanted: false

    function on(id) {
        const v = components[id]
        return v === undefined ? true : v === true
    }

    // ---- lookups used by the UI --------------------------------------------------
    function _find(list, field, id) {
        for (let i = 0; i < list.length; i++) if (list[i][field] === id) return list[i]
        return null
    }
    function comp(id)     { return _find(comps, "id", id) }
    function svc(id)      { return _find(svcs, "id", id) }
    function hyprItem(k)  { return _find(hypr, "key", k) }
    function hyprVal(k, fallback) {
        const h = _find(hypr, "key", k)
        return (h && h.value !== null && h.value !== undefined) ? h.value : fallback
    }

    // ---- read: settings.json ----------------------------------------------------
    // blockLoading: the file is tiny, and loading it before the first frame means
    // disabled panels are never created (and then destroyed) at start-up.
    FileView {
        path: root.dir + "/settings.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._read(text())
        onLoadFailed: root.components = ({})
    }

    // ---- wallpaper transition settings (hypr/Scripts/wallpaper-next.sh reads this) ----
    readonly property string transitionFile: Quickshell.env("HOME") + "/.local/state/hypr-wallpaper/transition.json"
    FileView {
        id: transitionView
        path: root.transitionFile
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._readTransition(text())
        onLoadFailed: root._readTransition("")
    }
    function _readTransition(t) {
        try {
            const j = t ? JSON.parse(t) : {}
            root.transitionMode = (j.mode === "random") ? "random" : "cycle"
            root.transitionType = (j.type || "").toString()
            const d = Number(j.duration); root.transitionDuration = (isFinite(d) && d > 0) ? d : 1.5
            const f = Number(j.fps); root.transitionFps = (isFinite(f) && f > 0) ? Math.round(f) : 60
        } catch (e) {
            root.transitionMode = "cycle"; root.transitionType = ""; root.transitionDuration = 1.5; root.transitionFps = 60
        }
    }
    function setTransition(key, value) {
        let mode = root.transitionMode
        let type = root.transitionType
        let duration = root.transitionDuration
        let fps = root.transitionFps
        if (key === "mode") mode = (value === "random") ? "random" : "cycle"
        if (key === "type") type = String(value || "").trim()
        if (key === "duration") { const d = Number(value); duration = (isFinite(d) && d >= 0.1 && d <= 10) ? d : duration }
        if (key === "fps") { const f = Number(value); fps = (isFinite(f) && f >= 1 && f <= 240) ? Math.round(f) : fps }
        root.transitionMode = mode; root.transitionType = type; root.transitionDuration = duration; root.transitionFps = fps
        const payload = JSON.stringify({ mode: mode, type: type, duration: duration, fps: fps })
        Quickshell.execDetached(["bash", "-c", "d=\"$HOME/.local/state/hypr-wallpaper\"; mkdir -p \"$d\"; printf '%s\n' \"$1\" > \"$d/transition.json\"", "sh", payload])
    }

    function _read(t) {
        try {
            const j = JSON.parse(t)
            components = (j && j.components) ? j.components : ({})
        } catch (e) { /* half-written file: keep the old state */ }
    }

    // ---- status intake (slice-wise, change-only) ---------------------------------
    property var _sig: ({})

    function _slice(name, value) {
        const s = JSON.stringify(value)
        if (_sig[name] === s) return false
        _sig[name] = s
        return true
    }

    function _intake(st) {
        if (st.components !== undefined && _slice("comps", st.components)) {
            comps = st.components
            const ids = st.components.map(c => c.id)
            if (_slice("compIds", ids)) compIds = ids
        }
        if (st.services !== undefined && _slice("svcs", st.services)) {
            svcs = st.services
            const ids = st.services.map(s => s.id)
            if (_slice("svcIds", ids)) svcIds = ids
        }
        if (st.hypr !== undefined && _slice("hypr", st.hypr)) {
            hypr = st.hypr
            const g = ({ Layout: [], Windows: [], Effects: [] })
            for (let i = 0; i < st.hypr.length; i++) {
                const h = st.hypr[i]
                if (!g[h.group]) g[h.group] = []
                g[h.group].push(h.key)
            }
            if (_slice("hyprKeys", g)) hyprKeys = g
        }
        if (st.controls !== undefined && _slice("ctl", st.controls)) ctl = st.controls
        loaded = true
    }

    // ---- write: serialised calls into ricectl.py --------------------------------
    property var _queue: []
    property bool _dispBusy: false
    property int _gen: 0              // bumped on every write; stale status reads are dropped
    property int _probeGen: 0
    property bool _refreshPending: false

    // writes of the same setting replace each other in the queue (slider drags)
    function _slot(a) {
        if (a[0] === "hypr" && a[1] === "set") return "hypr:" + a[2]
        if (a[0] === "control" && (a[1] === "brightness" || a[1] === "volume")) return "control:" + a[1]
        return ""
    }

    function run(args) {
        _gen++
        error = ""
        const k = _slot(args)
        if (k !== "") {
            for (let i = 0; i < _queue.length; i++) {
                if (_slot(_queue[i]) === k) { _queue[i] = args; _pump(); return }
            }
        }
        _queue.push(args)
        _pump()
    }

    function _pump() {
        busy = job.running || _queue.length > 0
        if (job.running || _queue.length === 0) return
        job.command = ["python3", root.script].concat(_queue.shift())
        job.running = true
    }

    Process {
        id: job
        stderr: StdioCollector { id: jobErr }
        onExited: (code) => {
            const lines = jobErr.text.trim().split("\n")
            if (code === 0) {
                root.saved = root._queue.length === 0
                if (root.saved) savedTimer.restart()
            } else {
                root.saved = false
                root.error = lines[lines.length - 1].replace(/^ricectl:\s*/, "")
                errorTimer.restart()
                root._queue = []                 // a failed change invalidates what followed it
            }
            if (root.keybindsWanted) root.refreshKeybinds()
            root._pump()
            if (!root.busy) {
                // failure: snap the UI back to reality now; success: confirm once things go quiet
                if (code !== 0) root.refresh(); else settle.restart()
            }
        }
    }

    Timer { id: settle;     interval: 260;  onTriggered: root.refresh() }
    Timer { id: savedTimer; interval: 1600; onTriggered: root.saved = false }
    Timer { id: errorTimer; interval: 6000; onTriggered: root.error = "" }

    // ---- read: ricectl status -----------------------------------------------------
    function refresh() {
        if (busy || probe.running) { _refreshPending = true; return }
        _probeGen = _gen
        probe.running = true
    }

    Process {
        id: probe
        command: ["python3", root.script, "status"]
        stdout: StdioCollector { id: probeOut }
        onExited: {
            // a write happened while we were reading: this answer is already out of date
            if (root._probeGen === root._gen) {
                try { root._intake(JSON.parse(probeOut.text)) } catch (e) { /* keep last good status */ }
            } else {
                root._refreshPending = true
            }
            if (root._refreshPending && !root.busy) { root._refreshPending = false; root.refresh() }
        }
    }

    // cheap poll for the Controls page: just brightness / volume / mute
    function refreshControls() {
        if (busy || ctlProbe.running) return
        ctlGen = _gen
        ctlProbe.running = true
    }
    property int ctlGen: 0

    Process {
        id: ctlProbe
        command: ["python3", root.script, "status", "--only", "controls"]
        stdout: StdioCollector { id: ctlOut }
        onExited: {
            if (root.ctlGen !== root._gen) return
            try { root._intake(JSON.parse(ctlOut.text)) } catch (e) { /* keep last */ }
        }
    }

    // ---- displays (hyprctl monitors) -----------------------------------------
    function refreshDisplays() {
        if (dispProbe.running) return
        dispProbe.running = true
    }
    Process {
        id: dispProbe
        command: ["python3", root.dir + "/scripts/displayctl.py", "list"]
        stdout: StdioCollector { id: dispOut }
        onExited: {
            try {
                const d = JSON.parse(dispOut.text)
                if (d && d.monitors) root.displays = d.monitors
            } catch (e) { /* keep last */ }
        }
    }
    function applyDisplay(name, mode, pos, scale) {
        if (!name) return
        Quickshell.execDetached(["python3", root.dir + "/scripts/displayctl.py", "apply", String(name), String(mode), String(pos || "auto"), String(scale || "1")])
        dispRefreshTimer.restart()
    }
    Timer { id: dispRefreshTimer; interval: 600; onTriggered: root.refreshDisplays() }

    function refreshKeybinds() {
        if (!kbProbe.running) kbProbe.running = true
    }

    Process {
        id: kbProbe
        command: ["python3", root.script, "keybinds", "list"]
        stdout: StdioCollector { id: kbOut }
        onExited: {
            try { root.keybinds = JSON.parse(kbOut.text) } catch (e) { /* keep last list */ }
        }
    }

    // ---- optimistic patches ------------------------------------------------------
    function _patchList(list, field, id, props) {
        const out = list.slice()
        for (let i = 0; i < out.length; i++) {
            if (out[i][field] === id) { out[i] = Object.assign({}, out[i], props); break }
        }
        return out
    }
    function _patchObj(obj, props) { return Object.assign({}, obj, props) }
    // after an optimistic patch the cached server snapshot no longer matches what the UI
    // shows; forgetting it guarantees the next real status overwrites the guess
    function _stale(name) { delete _sig[name] }

    // ---- verbs the UI uses ------------------------------------------------------
    function setComponent(id, v) {
        _stale("comps")
        comps = _patchList(comps, "id", id, { enabled: v })
        run(["component", id, v ? "on" : "off"])
    }
    function setService(id, v) {
        _stale("svcs")
        svcs = _patchList(svcs, "id", id, { enabled: v })
        run(["service", id, v ? "on" : "off"])
    }

    function hyprSet(key, v) {
        const val = (typeof v === "boolean") ? v : Number(v)
        _stale("hypr")
        hypr = _patchList(hypr, "key", key, { value: val, overridden: true })
        run(["hypr", "set", key, String(val)])
    }
    function hyprReset(key) {
        _stale("hypr")
        hypr = _patchList(hypr, "key", key, { overridden: false })
        run(["hypr", "reset", key])
    }
    function hyprResetAll() {
        _stale("hypr")
        hypr = hypr.map(h => Object.assign({}, h, { overridden: false }))
        run(["hypr", "reset-all"])
    }

    function control(kind, v) {                                   // brightness | volume
        const p = ({}); p[kind] = Number(v)
        _stale("ctl")
        ctl = _patchObj(ctl, p)
        run(["control", kind, String(Math.round(v))])
    }
    function setMute(v)    { _stale("ctl"); ctl = _patchObj(ctl, { muted: v });    run(["control", "mute", v ? "on" : "off"]) }
    function setMicMute(v) { _stale("ctl"); ctl = _patchObj(ctl, { micMuted: v }); run(["control", "mic", v ? "on" : "off"]) }

    function keybindSet(line, expect, combo) {
        run(["keybinds", "set", String(line), combo, "--expect", expect])
    }

    // existing tools, not re-implemented here
    function themectl(args) {
        Quickshell.execDetached(["python3", root.dir + "/scripts/themectl.py"].concat(args))
    }
    function wallpaper(arg) {
        const s = Quickshell.env("HOME") + "/.config/hypr/Scripts/wallpaper-next.sh"
        Quickshell.execDetached(arg ? ["bash", s, arg] : ["bash", s])
    }
}
