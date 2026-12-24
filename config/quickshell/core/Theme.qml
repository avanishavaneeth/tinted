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

// Reads theme.json (+ theme.wallpaper.json written by Matugen) and exposes the
// resolved palette as cBg, cFg, cOnDanger ... (the "c" prefix is deliberate: QML
// reads names like "onDanger" as signal handlers). Colors.qml maps them to your
// original names, so panels keep using Colors.bg, Colors.danger, etc.
Singleton {
    id: root

    property string mode: "custom"          // "custom" | "wallpaper"
    property string preset: ""
    property var pinned: []                 // keys that ignore wallpaper mode
    property var presets: ({})
    property string fontFamily: "JetBrains Mono Nerd Font"
    property int fadeMs: 260
    property int pollMs: 2000               // 0 = rely on file watching only
    property bool snap: false               // true while dragging a picker: no fade

    // ---- shape: one number that rounds (or squares) every corner in the shell ----
    property real shapeScale: 1.0           // 0 = square, 1 = default, 2.5 = pills
    property string shapeName: "default"
    property string _pendingShape: "1.00"
    readonly property var shapeOrder: ["sharp", "soft", "default", "round", "pill"]
    readonly property var shapeScales: ({ "sharp": 0.0, "soft": 0.5, "default": 1.0, "round": 1.5, "pill": 2.5 })
    function r(n) { return Math.round(n * shapeScale) }
    // radius for round things (d = diameter): square on "sharp", half-round on "soft", circle from "default" up
    function circle(d) { return d / 2 * Math.min(1, shapeScale) }
    function setShape(name) {
        if (shapeScales[name] === undefined) return
        shapeName = name
        shapeScale = shapeScales[name]
        shapeHold.restart()
        Quickshell.execDetached(["python3", _script, "shape", name])
    }
    function setShapeScale(v) {
        shapeScale = Math.max(0, Math.min(3, v))
        shapeName = "custom"
        _pendingShape = shapeScale.toFixed(2)
        shapeHold.restart()
        shapeFlush.restart()
    }
    function cycleShape(step) {
        const n = shapeOrder.length
        const i = Math.max(0, shapeOrder.indexOf(shapeName === "custom" ? "default" : shapeName))
        setShape(shapeOrder[(i + (step || 1) + n) % n])
    }
    Behavior on shapeScale { NumberAnimation { duration: Motion.ms(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    Timer { id: shapeFlush; interval: 400; onTriggered: Quickshell.execDetached(["python3", root._script, "shape", root._pendingShape]) }
    Timer { id: shapeHold; interval: 1500 }  // ignore our own file echo while true

    property color cBg: "#1d1009"
    property color cFg: "#f8ddd0"
    property color cLabel: "#f8ddd0"
    property color cLabel2: "#a38c81"
    property color cOnWallAccent: "#ffb68c"
    property color cFill2: "#170b05"
    property color cFill3: "#2b1c14"
    property color cHairline: "#a38c81"
    property color cSurface2: "#36271e"
    property color cNotchColor: "#ffb68c"
    property color cDanger: "#e5484d"
    property color cWarning: "#f2802a"
    property color cDangerSoft: "#ff8a80"
    property color cOnDanger: "#ffffff"
    property color cShadow: "#000000"
    property color cHighlight: "#ffffff"
    property color cMuted: "#888888"

    readonly property var keys: ['bg', 'fg', 'label', 'label2', 'onWallAccent', 'fill2', 'fill3', 'hairline', 'surface2', 'notchColor', 'danger', 'warning', 'dangerSoft', 'onDanger', 'shadow', 'highlight', 'muted']

    property var _custom: ({})
    property var _wall: ({})
    property var _hold: ({})              // values just set from QML, until the file catches up
    property string _pendingKey: ""
    property string _pendingHex: ""
    readonly property string _dir: Quickshell.shellDir ? Quickshell.shellDir
                                  : (Quickshell.env("HOME") + "/.config/quickshell")
    readonly property string _script: _dir + "/scripts/themectl.py"
    property string _lastText: ""
    property bool _warned: false
    property string _lastWall: ""

    Behavior on cBg { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cFg { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cLabel { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cLabel2 { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cOnWallAccent { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cFill2 { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cFill3 { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cHairline { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cSurface2 { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cNotchColor { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cDanger { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cWarning { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cDangerSoft { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cOnDanger { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cShadow { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cHighlight { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
    Behavior on cMuted { enabled: !root.snap; ColorAnimation { duration: Motion.ms(root.fadeMs); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }

    function _name(key) { return "c" + key.charAt(0).toUpperCase() + key.slice(1) }
    function get(key) { return root[_name(key)] }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    function _valid(v) {
        return typeof v === "string" && /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(v)
    }
    function _parse(text) {
        try { return JSON.parse(text) } catch (e) { return null }   // half-written file: keep old state
    }

    function _apply() {
        const useWall = root.mode === "wallpaper"
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i]
            let v = _custom[k]
            if (useWall && pinned.indexOf(k) < 0 && _valid(_wall[k]))
                v = _wall[k]
            if (_valid(_hold[k]))
                v = _hold[k]
            if (_valid(v))
                root[_name(k)] = v
        }
    }

    // ---- helpers for a colour picker (they call themectl, which writes theme.json) ----
    function setColor(key, hex) {
        const h = Object.assign({}, _hold)
        h[key] = String(hex)
        _hold = h
        _pendingKey = key
        _pendingHex = String(hex)
        _apply()
        flushTimer.restart()
        holdTimer.restart()
    }
    function applyPreset(name) {
        if (!presets[name]) return
        _hold = ({})
        _custom = Object.assign({}, _custom, presets[name])
        mode = "custom"
        _apply()
        Quickshell.execDetached(["python3", _script, "preset", name])
    }
    function setMode(m) {
        mode = (m === "wallpaper") ? "wallpaper" : "custom"
        _apply()
        Quickshell.execDetached(["python3", _script, "mode", mode])
    }

    Timer {
        id: flushTimer
        interval: 500
        onTriggered: {
            if (root._pendingKey !== "")
                Quickshell.execDetached(["python3", root._script, "set", root._pendingKey, root._pendingHex])
        }
    }
    Timer {
        id: holdTimer
        interval: 3000
        onTriggered: { root._hold = ({}); root._apply() }
    }

    FileView {
        id: customFile
        path: root._dir + "/theme.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const txt = customFile.text()
            if (txt === root._lastText) return
            const t = root._parse(txt)
            if (!t) { console.warn("Theme: theme.json is not valid JSON, keeping previous colours"); return }
            root._lastText = txt
            root.mode = (t.mode === "wallpaper") ? "wallpaper" : "custom"
            root.preset = t.preset || ""
            root.pinned = Array.isArray(t.pinned) ? t.pinned : []
            root.presets = t.presets || ({})
            if (t.font && t.font.family) root.fontFamily = t.font.family
            root.fadeMs = (typeof t.fadeMs === "number") ? t.fadeMs : 260
            root.pollMs = (typeof t.pollMs === "number") ? t.pollMs : 2000
            if (!shapeHold.running && t.shape && typeof t.shape.scale === "number") {
                root.shapeName = t.shape.name || "custom"
                root.shapeScale = Math.max(0, Math.min(3, t.shape.scale))
            }
            root._custom = t.colors || ({})
            root._apply()
            console.log("Theme: loaded " + customFile.path + " (mode=" + root.mode + ", bg=" + root.cBg + ")")
        }
        onLoadFailed: {
            if (!root._warned) {
                root._warned = true
                console.warn("Theme: cannot read " + customFile.path + " - using built-in colours")
            }
        }
    }

    FileView {
        id: wallFile
        path: root._dir + "/theme.wallpaper.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const txt = wallFile.text()
            if (txt === root._lastWall) return
            const t = root._parse(txt)
            if (!t) return
            root._lastWall = txt
            root._wall = t.colors ? t.colors : t
            root._apply()
            console.log("Theme: wallpaper palette loaded (" + Object.keys(root._wall).length + " colours, mode=" + root.mode + ")")
        }
        onLoadFailed: {}                  // no wallpaper file yet: fine in custom mode
    }

    // Safety net in case the file watcher misses an atomic replace.
    Timer {
        interval: Math.max(500, root.pollMs)
        running: root.pollMs > 0
        repeat: true
        onTriggered: {
            customFile.reload()
            wallFile.reload()
        }
    }
}
