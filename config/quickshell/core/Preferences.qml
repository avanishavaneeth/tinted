// Preferences.qml - the shell's single source of truth for user preferences.
//
// Saved values live in preferences.json (written only by scripts/prefsctl.py).
// Temporary mode overrides live in mode-state.json (written only by
// scripts/modectl.py). A mode never edits the saved file, so leaving the mode
// always restores exactly what the user had before.
//
// Time formatting helpers live here too: every clock in the shell calls them,
// so there is exactly one 12/24-hour preference.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import "../core/ClockFormat.js" as CF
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
    readonly property string prefsScript: root.dir + "/scripts/prefsctl.py"
    readonly property string modeScript: root.dir + "/scripts/modectl.py"

    // ---- saved preferences --------------------------------------------------------
    property bool clock24h: false
    property int panelOpacity: 82          // 30..100 %, panel background only (30 = readability floor)
    property bool reducedMotion: false
    // Notifications: silence popups and sounds without changing the interface mode.
    // NotificationCenter keeps its live `dnd` in step with this value.
    property bool notifyDnd: false
    property bool borders: false           // outlines on shell surfaces + Hyprland window borders (off = none)
    property bool weatherEnabled: true     // bar weather widget (Weather.qml)
    property string weatherUnit: "c"       // c | f
    property real weatherLat: 9.93         // preset: Kochi. 0 + 0 = locate from IP
    property real weatherLon: 76.27
    property string weatherProvider: "open-meteo"   // open-meteo | openweathermap | weatherapi (see Weather.qml)
    property var weatherKeys: ({})         // provider id -> API key, read from secrets.json (never preferences.json)
    property bool _bordersSeen: false
    // Width for a decorative outline: the requested width when borders are on, otherwise 0.
    function bw(w) { return root.borders ? w : 0 }

    // ---- temporary mode overrides -------------------------------------------------
    property string mode: "active"
    property var overrides: ({})
    property string feedback: ""
    property bool busy: false
    property string error: ""

    function value(key, fallback) {
        const v = root.overrides[key]
        return v === undefined || v === null ? fallback : v
    }

    readonly property real opacity: Math.max(30, Math.min(100, Number(value("panelOpacity", root.panelOpacity))))
    readonly property real opacityAlpha: root.opacity / 100
    // Fill alpha of every translucent surface = the Panel opacity slider. Do Not Disturb and Focus are solid.
    readonly property real variantAlpha: root.solid ? 1.0 : root.opacityAlpha
    // Mode speed multiplier (higher = faster). Never written to the saved file.
    readonly property real animationScale: Math.max(0.2, Number(value("animationScale", 1)))
    readonly property bool hideDistractions: value("hideDistractions", false) === true

    // ---- UI mode (temporary, set by scripts/modectl.py through mode-state.json) --------
    //   default  translucent panels, bar, widgets, Rofi
    //   dnd      Do Not Disturb: solid surfaces, disc / fluid shapes, island bar, nothing disturbs
    //   focus    no bar, no widgets, no Rofi; the Focus launcher is the way in
    readonly property string uiMode: {
        const m = String(value("uiMode", "default"))
        if (m === "zen") return "dnd"        // old saved name
        return m === "dnd" || m === "focus" ? m : "default"
    }
    readonly property bool dnd: uiMode === "dnd"
    readonly property bool zen: dnd         // legacy alias for older panels
    readonly property bool focusMode: uiMode === "focus"
    readonly property bool solid: zen || focusMode      // no blur or transparency in these modes

    // ---- clock formatting ----------------------------------------------------------
    // All text comes from ClockFormat.js (numeric hour, no Qt format strings), because
    // Qt.formatDateTime treats "h"/"hh" as 24-hour unless "AP" is also present.
    function time(date, seconds) { return date ? CF.time(date, root.clock24h, !!seconds, false) : "" }
    function shortTime(date) { return date ? CF.clockOnly(date, root.clock24h, false, false) : "" }
    function hours(date) { return CF.hourText(date, root.clock24h, true) }
    function hourNumber(date) { return CF.hourText(date, root.clock24h, false) }
    function minutes(date) { return CF.minuteText(date) }
    function seconds(date) { return CF.secondText(date) }
    function ampm(date) { return CF.ampm(date, root.clock24h) }
    function digits(date) { return CF.digits(date, root.clock24h, true) }
    function vertical(date) { return CF.vertical(date, root.clock24h) }
    function fromHM(h, m) { return CF.timeFromHM(h, m, root.clock24h) }
    function clockHint() { return root.clock24h ? "24-hour" : "12-hour" }

    // ---- transient feedback (bar style, mode, layout) ------------------------------
    function showFeedback(text) {
        root.feedback = String(text)
        feedbackTimer.restart()
    }
    Timer { id: feedbackTimer; interval: 1400; onTriggered: root.feedback = "" }

    // ---- saved preference writes (optimistic + serialised) ------------------------
    property var _queue: []
    function set(key, v) {
        let value = v
        if (key === "panelOpacity") value = Math.max(30, Math.min(100, Math.round(Number(v))))
        if (key === "clock24h" || key === "reducedMotion" || key === "notifyDnd" || key === "borders" || key === "weatherEnabled") value = !!v
        if (key === "weatherUnit") value = v === "f" ? "f" : "c"
        if (key === "weatherProvider") value = (v === "openweathermap" || v === "weatherapi") ? v : "open-meteo"
        if (key === "weatherLat") value = Math.max(-90, Math.min(90, Number(v) || 0))
        if (key === "weatherLon") value = Math.max(-180, Math.min(180, Number(v) || 0))
        if (key === "clock24h") root.clock24h = value
        else if (key === "panelOpacity") root.panelOpacity = value
        else if (key === "reducedMotion") root.reducedMotion = value
        else if (key === "notifyDnd") root.notifyDnd = value
        else if (key === "weatherEnabled") root.weatherEnabled = value
        else if (key === "weatherUnit") root.weatherUnit = value
        else if (key === "weatherProvider") root.weatherProvider = value
        else if (key === "weatherLat") root.weatherLat = value
        else if (key === "weatherLon") root.weatherLon = value
        else if (key === "borders") { root.borders = value; root._applyBorders() }
        root._queue.push(["set", key, String(value)])
        root._pump()
    }
    // Window borders follow the same switch (runtime only; look.lua ships with border_size = 0)
    function _applyBorders() {
        Quickshell.execDetached(["hyprctl", "keyword", "general:border_size", root.borders ? "1" : "0"])
    }
    function setClock24h(v) { root.set("clock24h", v) }
    function setPanelOpacity(v) { root.set("panelOpacity", v) }
    function reset(key) {
        root._queue.push(["reset", key])
        root._pump()
    }

    function _pump() {
        busy = writer.running || root._queue.length > 0
        if (writer.running || root._queue.length === 0) return
        writer.command = ["python3", root.prefsScript].concat(root._queue.shift())
        writer.running = true
    }
    Process {
        id: writer
        stdout: StdioCollector { id: writerOut }
        stderr: StdioCollector { id: writerErr }
        onExited: code => {
            if (code !== 0) {
                root.error = writerErr.text.trim().split("\n").pop() || "preference write failed"
                errorTimer.restart()
            }
            root._pump()
            if (!root.busy) prefs.reload()
        }
    }
    Timer { id: errorTimer; interval: 5000; onTriggered: root.error = "" }

    FileView {
        id: prefs
        path: root.dir + "/preferences.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._readPrefs(text())
        onLoadFailed: root._readPrefs("{}")
    }
    function _readPrefs(t) {
        let j
        try { j = JSON.parse(t) } catch (e) { return }   // half-written file: keep last good values
        if (!j || typeof j !== "object") return
        if (typeof j.clock24h === "boolean") root.clock24h = j.clock24h
        if (typeof j.panelOpacity === "number") root.panelOpacity = Math.max(0, Math.min(100, j.panelOpacity))
        if (typeof j.reducedMotion === "boolean") root.reducedMotion = j.reducedMotion
        if (typeof j.notifyDnd === "boolean") root.notifyDnd = j.notifyDnd
        if (typeof j.weatherEnabled === "boolean") root.weatherEnabled = j.weatherEnabled
        if (j.weatherUnit === "c" || j.weatherUnit === "f") root.weatherUnit = j.weatherUnit
        if (j.weatherProvider === "open-meteo" || j.weatherProvider === "openweathermap" || j.weatherProvider === "weatherapi") root.weatherProvider = j.weatherProvider
        if (typeof j.weatherLat === "number") root.weatherLat = j.weatherLat
        if (typeof j.weatherLon === "number") root.weatherLon = j.weatherLon
        if (typeof j.borders === "boolean") {
            const bchanged = j.borders !== root.borders
            root.borders = j.borders
            const first = !root._bordersSeen
            root._bordersSeen = true
            if (bchanged || (first && j.borders)) root._applyBorders()
        }
    }

    function reportError(msg) { root.error = String(msg); errorTimer.restart() }

    // ---- secrets (API keys): written by prefsctl.py to secrets.json, git-ignored, chmod 600 ----
    property var _secretQ: []
    function setSecret(key, v) {
        const val = String(v).trim()
        if (key.indexOf("weatherKey_") === 0) {                        // optimistic
            const o = Object.assign({}, root.weatherKeys)
            o[key.slice(11)] = val
            root.weatherKeys = o
        }
        root._secretQ.push([key, val])
        root._pumpSecret()
    }
    function _pumpSecret() {
        if (secretJob.running || root._secretQ.length === 0) return
        const job = root._secretQ.shift()
        secretJob.environment = ({ "IRODORI_SECRET_VALUE": job[1] })
        secretJob.command = ["python3", root.prefsScript, "secret", job[1] === "" ? "clear" : "set", job[0]]
        secretJob.running = true
    }
    Process {
        id: secretJob
        stderr: StdioCollector { id: secretErr }
        onExited: code => {
            if (code !== 0) {
                root.error = secretErr.text.trim().split("\n").pop() || "could not save the key"
                errorTimer.restart()
                secretsFile.reload()
            }
            root._pumpSecret()
        }
    }
    FileView {
        id: secretsFile
        path: root.dir + "/secrets.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._readSecrets(text())
        onLoadFailed: root.weatherKeys = ({})
    }
    function _readSecrets(t) {
        let j
        try { j = JSON.parse(t) } catch (e) { return }
        if (!j || typeof j !== "object") return
        const o = {}
        for (const k in j) if (k.indexOf("weatherKey_") === 0 && typeof j[k] === "string") o[k.slice(11)] = j[k]
        if (o.openweathermap === undefined && typeof j.weatherApiKey === "string") o.openweathermap = j.weatherApiKey   // older single-key file
        root.weatherKeys = o
    }

    // ---- mode writes ----------------------------------------------------------------
    function setMode(name) {
        root._queueMode = String(name)
        modeJob.command = ["python3", root.modeScript, "set", String(name)]
        modeJob.running = true
    }
    function clearMode() { root.setMode("active") }
    function cycleMode() { root.setMode("cycle") }
    property string _queueMode: ""

    Process {
        id: modeJob
        stdout: StdioCollector { id: modeOut }
        stderr: StdioCollector { id: modeErr }
        onExited: code => {
            if (code === 0) {
                const msg = modeOut.text.trim()
                root.showFeedback(msg || "Mode: " + root._queueMode)
                modeFile.reload()
            } else {
                root.error = modeErr.text.trim().split("\n").pop() || "mode change failed"
                errorTimer.restart()
            }
        }
    }

    FileView {
        id: modeFile
        path: root.dir + "/mode-state.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._readMode(text())
        onLoadFailed: root._readMode("{}")
    }
    function _readMode(t) {
        let j
        try { j = JSON.parse(t) } catch (e) { return }
        if (!j || typeof j !== "object") return
        root.mode = typeof j.mode === "string" ? j.mode : "active"
        root.overrides = (j.overrides && typeof j.overrides === "object") ? j.overrides : ({})
    }
}
