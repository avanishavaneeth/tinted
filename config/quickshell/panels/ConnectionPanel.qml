import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Scope {
    id: root

    // ── Hand-off with the other panels (PanelSwitcher + MorphReveal) ──
    // Opening this panel while another is open morphs that one into this one.
    onOpenedChanged: opened ? PanelSwitcher.open("connection") : PanelSwitcher.close("connection")
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "connection" && root.opened) root.opened = false }
    }

    // ───────────── Placement (same approach as ClockDrawer / MusicWidget) ─────────────
    // The bar position comes from the bar settings; the panel grows out of that
    // screen edge, tucked into the RIGHT side (the music widget uses the left).
    readonly property string barPosition: BarSettings.activePosition === "bottom" ? "bottom" : "top"   // left/right fall back to top
    readonly property bool barAtBottom: barPosition === "bottom"
    property bool isLaptop: true                // set by scripts/chassis.py
    Process {
        running: true
        command: ["python3", Quickshell.shellDir + "/scripts/chassis.py"]
        stdout: SplitParser { onRead: data => { try { root.isLaptop = JSON.parse(data).laptop } catch (e) {} } }
    }
    property int barEdgeOffset: 72         // distance from the screen edge (bar height + margin + gap), same as ClockDrawer
    property int sideMargin: 16            // distance from the right screen edge


    // Open / close progress, drives the grow-out-of-the-bar animation.
    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: Motion.panel(root.opened ? 460 : 240)
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened ? Motion.decel : Motion.accel
        }
    }

    // ───────────── state ─────────────
    property bool opened: false
    property string mode: "wifi"
    property string runMode: "wifi"
    property string selectedId: ""
    property string selectedName: ""
    property string message: ""
    property string scanError: ""
    property string pendingPassword: ""
    property string actorKind: "connect"
    property var devices: []
    property bool busy: false
    property bool scanning: false
    property bool needPassword: false
    property bool triedPassword: false
    property bool queued: false
    property string linkedId: ""
    property real linkProgress: 0
    property real connectedAt: 0
    readonly property string helper: Quickshell.env("HOME") + "/.config/quickshell/scripts/connection-helper.py"
    readonly property var selected: findDevice(selectedId)
    readonly property bool selectedConnected: selected ? selected.connected : false

    // ───────────── helpers ─────────────
    function now() { return Date.now() / 1000 }
    function findDevice(id) {
        for (let i = 0; i < devices.length; i++) if (devices[i].id === id) return devices[i]
        return null
    }
    function parse(out, err) {
        try { return JSON.parse(out) } catch (e) { return { ok: false, error: err || "Invalid helper response" } }
    }
    function firstLine(s) { return String(s || "").trim().split("\n")[0] }

    function setLinked(id) {
        if (id === linkedId) return
        linkedId = id
        linkProgress = 0
        if (id) linkAnim.restart(); else linkAnim.stop()
    }
    function remap(connectedFn) {
        const out = []
        for (let i = 0; i < devices.length; i++) {
            const d = devices[i]
            out.push({ name: d.name, id: d.id, signal: d.signal, secure: d.secure,
                       kind: d.kind, connected: connectedFn(d) })
        }
        devices = out
    }

    // ───────────── actions ─────────────
    function open(m) {
        mode = m
        opened = true
        selectedId = ""
        needPassword = false
        scan()
    }
    function switchMode(m) {
        if (mode === m) return
        mode = m
        selectedId = ""
        needPassword = false
        devices = []
        setLinked("")
        scan()
    }
    function scan() {
        if (scanner.running) { queued = true; return }
        scanning = true
        scanError = ""
        runMode = mode
        scanner.command = ["python3", helper, mode === "wifi" ? "wifi-list" : "bluetooth-list"]
        scanner.running = true
    }
    function choose(item) {
        selectedId = item.id
        selectedName = item.name
        message = item.connected ? "Connected" : ""
    }
    // One click on a node: select it and try to connect straight away.
    function activate(item) {
        choose(item)
        needPassword = false
        if (item.connected || busy) return
        connectSelected("")
    }
    function connectSelected(pw) {
        if (!selectedId || busy) return
        busy = true
        actorKind = "connect"
        triedPassword = !!pw
        message = "Connecting…"
        if (mode === "wifi") {
            pendingPassword = (pw || "") + "\n"
            actor.command = ["python3", helper, "wifi-connect", selectedId]
        } else {
            pendingPassword = ""
            actor.command = ["python3", helper, "connect", selectedId]
        }
        actor.running = true
    }
    function disconnectSelected() {
        if (!selectedId || busy) return
        busy = true
        actorKind = "disconnect"
        message = "Disconnecting…"
        pendingPassword = ""
        actor.command = ["python3", helper, "disconnect", selectedId]
        actor.running = true
    }
    function primaryAction(pw) {
        if (selectedConnected) { if (mode === "bluetooth") disconnectSelected(); return }
        connectSelected(needPassword ? pw : "")
    }

    IpcHandler {
        target: "connectionpanel"
        function wifi() { root.open("wifi") }
        function bluetooth() { root.open("bluetooth") }
        function toggle() { if (root.opened) root.opened = false; else root.open(root.mode) }
        function close() { root.opened = false }
    }

    Timer { id: rescanTimer; interval: 80; onTriggered: root.scan() }
    Timer { id: hideTimer; interval: 1500; onTriggered: if (!root.busy) root.selectedId = "" }
    NumberAnimation { id: linkAnim; target: root; property: "linkProgress"; from: 0; to: 1
                      duration: Motion.panel(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }

    // ───────────── backend processes ─────────────
    Process {
        id: scanner
        stdout: StdioCollector { id: scanOut }
        stderr: StdioCollector { id: scanErr }
        onExited: {
            root.scanning = false
            const r = root.parse(scanOut.text, scanErr.text)
            if (root.runMode === root.mode) {
                if (r.ok && r.items) {
                    let items = r.items.slice(0, 14)
                    // Right after connecting, NetworkManager can lag behind; keep our link.
                    if (root.now() - root.connectedAt < 8 && root.linkedId && !items.some(d => d.connected)) {
                        items = items.map(d => ({ name: d.name, id: d.id, signal: d.signal, secure: d.secure,
                                                  kind: d.kind, connected: d.id === root.linkedId }))
                    }
                    root.devices = items
                    const c = items.find(d => d.connected)
                    root.setLinked(c ? c.id : "")
                } else {
                    root.scanError = root.firstLine(r.error) || "Scan failed"
                }
            }
            if (root.queued) { root.queued = false; rescanTimer.start() }
        }
    }

    Process {
        id: actor
        stdinEnabled: true
        stdout: StdioCollector { id: actOut }
        stderr: StdioCollector { id: actErr }
        onStarted: {
            if (root.pendingPassword.length) {
                write(root.pendingPassword)
                root.pendingPassword = ""
            }
        }
        onExited: {
            root.busy = false
            const r = root.parse(actOut.text, actErr.text)
            if (r.ok && root.actorKind === "connect") {
                const id = root.selectedId
                root.message = "Connected"
                root.needPassword = false
                root.connectedAt = root.now()
                root.remap(d => d.id === id ? true : (root.mode === "wifi" ? false : d.connected))
                root.setLinked(id)
                hideTimer.restart()
                rescanTimer.start()
            } else if (r.ok) {
                const id = root.selectedId
                root.message = "Disconnected"
                root.remap(d => d.id === id ? false : d.connected)
                root.setLinked("")
                hideTimer.restart()
                rescanTimer.start()
            } else if (root.mode === "wifi" && !root.triedPassword && root.selected && root.selected.secure) {
                // Not a saved network: ask for the password.
                root.needPassword = true
                root.message = "Password needed"
            } else {
                root.message = root.firstLine(r.error) || "Operation failed"
            }
        }
    }

    // ───────────── UI ─────────────
    PanelWindow {
        id: panel
        visible: root.opened || morph.t > 0
        screen: ShellState.focusedScreen
        exclusionMode: ExclusionMode.Ignore

        // Fullscreen + input mask: the panel can morph to/from anywhere on screen,
        // while clicks outside it still reach the windows below.
        anchors { top: true; bottom: true; left: true; right: true }
        mask: Region { item: root.opened ? bodySlot : null }
        color: "transparent"
        WlrLayershell.namespace: "quickshell:connection"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Where the panel sits: top-right (or bottom-right), just below (or above) the bar.
        Item {
            id: bodySlot
            x: parent.width - (BarSettings.slide ? 0 : root.sideMargin) - width
            y: root.barAtBottom ? parent.height - root.barEdgeOffset - height : root.barEdgeOffset
            width: 820
            height: 570
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "connection"
            slideFrom: "right"
            fromBar: BarSettings.style === "island"   // compact bar: spawn from the pill
            shown: root.opened
            originItem: bodySlot
            screenName: panel.screen ? panel.screen.name : ""
            // Plain open: grows out of the bar from the corner nearest it.
            openPivot: Qt.point(1, root.barAtBottom ? 1 : 0)
            openScaleX: 0.82
            openScaleY: 0.4
            openX: 22
            openY: root.barAtBottom ? 26 : -26
            openDuration: Motion.panelOpenMs
            closeDuration: Motion.panelCloseMs

        SlideSurface { target: body; edge: "right" }

        G2Rect {
            id: body
            x: bodySlot.x
            y: bodySlot.y
            width: bodySlot.width
            height: bodySlot.height
            radius: Theme.r(28)
            color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
            border.width: BarSettings.slide ? 0 : Preferences.bw(Surface.borderWidth)
            border.color: Surface.border
            clip: true

            // ── Roaming background icon: drifts around the whole panel ──

            // ── Header: mode switch, status, refresh ──
            Item {
                id: header
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 26 }
                height: 44

                G2Rect {
                    id: seg
                    width: 120; height: 44; radius: Theme.r(22)
                    color: "transparent"
                    border.width: Preferences.bw(1)
                    border.color: M3.outline
                    G2Rect {
                        width: 56; height: 36; radius: Theme.r(18); y: 4
                        x: root.mode === "wifi" ? 4 : 60
                        color: M3.primaryContainer
                        Behavior on x { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    Text {
                        x: 4; width: 56; height: 44
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: "󰖩"; font.family: Appearance.font; font.pixelSize: 22
                        color: root.mode === "wifi" ? M3.primaryContainerText : M3.surfaceText
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchMode("wifi") }
                    }
                    Text {
                        x: 60; width: 56; height: 44
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: "󰂯"; font.family: Appearance.font; font.pixelSize: 22
                        color: root.mode === "bluetooth" ? M3.primaryContainerText : M3.surfaceText
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchMode("bluetooth") }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    color: Colors.label2
                    font.family: Appearance.font; font.pixelSize: 12
                    text: root.scanError ? root.scanError
                        : root.scanning ? "Scanning…"
                        : root.devices.length === 0 ? "Nothing found"
                        : root.devices.length + (root.mode === "wifi" ? " networks" : " devices")
                }

                G2Rect {
                    anchors.right: parent.right
                    width: 44; height: 44; radius: Theme.r(22)
                    color: Colors.surface2
                    Text {
                        anchors.centerIn: parent
                        text: "󰑐"; color: Colors.fg
                        font.family: Appearance.font; font.pixelSize: 20
                        RotationAnimator on rotation {
                            running: root.scanning; from: 0; to: 360; duration: Motion.panel(900); loops: Animation.Infinite
                        }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.scan() }
                }
            }

            // ── Constellation ──
            Item {
                id: stage
                anchors { top: header.bottom; topMargin: 6; left: parent.left; right: parent.right
                          bottom: parent.bottom; bottomMargin: 90 }

                Canvas {
                    id: sky
                    anchors.fill: parent

                    // ── interaction state ──────────────────────────────
                    property int hovered: -1
                    property int activeIndex: -1          // node being dragged or springing
                    property bool dragging: false
                    property real offsetX: 0              // current pull from home
                    property real offsetY: 0
                    readonly property bool displaced: activeIndex >= 0
                                                     && (Math.abs(offsetX) > 0.5 || Math.abs(offsetY) > 0.5)

                    // ── geometry ───────────────────────────────────────
                    // Orbital home position (no offset).
                    function homePos(i, d) {
                        const n = Math.max(1, root.devices.length)
                        const t = root.now()
                        const a = -Math.PI / 2 + i * (Math.PI * 2 / n)
                                  + Math.sin(t * 0.45 + i * 1.9) * 0.045
                        const m = Math.min(width, height) / 2 - 34
                        const k = Math.min(1.9, width / height)
                        const r = m * (0.45 + (100 - d.signal) / 100 * 0.55)
                                  + Math.sin(t * 0.7 + i * 2.3) * 4
                        return {
                            x: width / 2 + Math.cos(a) * r * k,
                            y: height / 2 + Math.sin(a) * r
                        }
                    }
                    // Drawn position = home + offset (only for the active node).
                    function nodePos(i, d) {
                        const p = homePos(i, d)
                        if (i === activeIndex) {
                            p.x += offsetX
                            p.y += offsetY
                        }
                        return p
                    }
                    function hitTest(mx, my) {
                        let best = -1, bestDist = 32 * 32
                        for (let i = 0; i < root.devices.length; i++) {
                            const p = nodePos(i, root.devices[i])
                            const dx = p.x - mx, dy = p.y - my
                            const dist = dx * dx + dy * dy
                            if (dist < bestDist) { bestDist = dist; best = i }
                        }
                        return best
                    }

                    // ── drag controller ────────────────────────────────
                    function beginDrag(index, mx, my) {
                        spring.stop()
                        activeIndex = index
                        dragging = true
                        offsetX = 0
                        offsetY = 0
                        drag.originX = mx
                        drag.originY = my
                        drag.moved = false
                        if (index >= 0 && index < root.devices.length)
                            root.choose(root.devices[index])
                    }
                    function updateDrag(mx, my) {
                        if (!dragging) return
                        offsetX = mx - drag.originX
                        offsetY = my - drag.originY
                        if (Math.abs(offsetX) > 5 || Math.abs(offsetY) > 5)
                            drag.moved = true
                        requestPaint()
                    }
                    function endDrag() {
                        if (!dragging) return
                        dragging = false
                        if (!drag.moved) {
                            // pure click → activate
                            const i = activeIndex
                            activeIndex = -1
                            offsetX = 0
                            offsetY = 0
                            if (i >= 0 && i < root.devices.length)
                                root.activate(root.devices[i])
                        } else {
                            // spring home
                            spring.restart()
                        }
                    }
                    function cancelDrag() {
                        if (!dragging) return
                        dragging = false
                        spring.restart()
                    }

                    // Spring back to origin (OutBack for a soft overshoot).
                    ParallelAnimation {
                        id: spring
                        NumberAnimation {
                            target: sky; property: "offsetX"; to: 0
                            duration: Motion.panel(540); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
                        }
                        NumberAnimation {
                            target: sky; property: "offsetY"; to: 0
                            duration: Motion.panel(540); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
                        }
                        onFinished: {
                            sky.activeIndex = -1
                            sky.offsetX = 0
                            sky.offsetY = 0
                        }
                    }

                    // ── drawing helpers ────────────────────────────────
                    function ring(c, cx, cy, rx, ry) {
                        c.beginPath()
                        for (let s = 0; s <= 72; s++) {
                            const th = s / 72 * Math.PI * 2
                            const x = cx + Math.cos(th) * rx
                            const y = cy + Math.sin(th) * ry
                            if (s === 0) c.moveTo(x, y); else c.lineTo(x, y)
                        }
                        c.stroke()
                    }
                    function packet(c, x0, y0, x1, y1, ph, color, r) {
                        for (let s = 0; s < 4; s++) {
                            const q = ph - s * 0.018
                            if (q < 0 || q > 1) continue
                            c.globalAlpha = (1 - s / 4) * 0.9
                            c.fillStyle = color
                            c.beginPath()
                            c.arc(x0 + (x1 - x0) * q, y0 + (y1 - y0) * q, r * (1 - s * 0.15), 0, Math.PI * 2)
                            c.fill()
                        }
                    }

                    onPaint: {
                        const c = getContext("2d")
                        const t = root.now()
                        c.clearRect(0, 0, width, height)
                        const cx = width / 2, cy = height / 2
                        const m = Math.min(width, height) / 2 - 34
                        const k = Math.min(1.9, width / height)
                        const devs = root.devices

                        // orbit rings
                        c.lineWidth = 1
                        c.strokeStyle = Colors.hairline
                        for (let n = 0; n < 3; n++) {
                            const rr = m * (0.45 + n * 0.28) + Math.sin(t * 0.8 + n) * 3
                            c.globalAlpha = 0.5 - n * 0.12
                            ring(c, cx, cy, rr * k, rr)
                        }

                        // links
                        c.lineCap = "round"
                        for (let i = 0; i < devs.length; i++) {
                            const d = devs[i]
                            const p = nodePos(i, d)
                            if (d.connected) {
                                const e = root.linkProgress
                                const ex = cx + (p.x - cx) * e, ey = cy + (p.y - cy) * e
                                c.strokeStyle = Colors.wallAccent
                                c.globalAlpha = 0.18; c.lineWidth = 9
                                c.beginPath(); c.moveTo(cx, cy); c.lineTo(ex, ey); c.stroke()
                                c.globalAlpha = 0.9; c.lineWidth = 2.2
                                c.beginPath(); c.moveTo(cx, cy); c.lineTo(ex, ey); c.stroke()
                                if (e >= 1) {
                                    for (let j = 0; j < 3; j++) {
                                        packet(c, cx, cy, p.x, p.y, (t * 0.55 + j / 3) % 1, Colors.wallAccent, 3.4)
                                        packet(c, p.x, p.y, cx, cy, (t * 0.7 + j / 3 + 0.17) % 1, Colors.label2, 2.8)
                                    }
                                    const ph = (t % 1.6) / 1.6
                                    c.strokeStyle = Colors.wallAccent
                                    c.lineWidth = 1.6
                                    c.globalAlpha = (1 - ph) * 0.55
                                    c.beginPath(); c.arc(p.x, p.y, 9 + ph * 20, 0, Math.PI * 2); c.stroke()
                                }
                            } else if (root.busy && d.id === root.selectedId) {
                                c.strokeStyle = Colors.wallAccent
                                c.globalAlpha = 0.22; c.lineWidth = 1.5
                                c.beginPath(); c.moveTo(cx, cy); c.lineTo(p.x, p.y); c.stroke()
                                for (let j = 0; j < 5; j++)
                                    packet(c, cx, cy, p.x, p.y, (t * 1.6 + j / 5) % 1, Colors.wallAccent, 3)
                            }
                        }

                        // nodes + labels
                        c.font = "11px JetBrainsMono Nerd Font"
                        c.textAlign = "center"
                        for (let i = 0; i < devs.length; i++) {
                            const d = devs[i]
                            const p = nodePos(i, d)
                            const sel = d.id === root.selectedId
                            const hov = i === hovered || i === activeIndex
                            const pulled = i === activeIndex && displaced
                            const rad = 5 + d.signal / 20 + (hov ? 3 : 0) + (sel ? 2 : 0) + (pulled ? 2 : 0)

                            // rubber-band back to home while displaced
                            if (pulled) {
                                const home = homePos(i, d)
                                c.strokeStyle = Colors.wallAccent
                                c.globalAlpha = 0.4
                                c.lineWidth = 1.5
                                c.setLineDash([5, 4])
                                c.beginPath(); c.moveTo(home.x, home.y); c.lineTo(p.x, p.y); c.stroke()
                                c.setLineDash([])
                            }

                            if (sel || pulled) {
                                c.globalAlpha = 0.6; c.lineWidth = 1.5; c.strokeStyle = Colors.wallAccent
                                c.beginPath(); c.arc(p.x, p.y, rad + 6 + Math.sin(t * 4) * 1.2, 0, Math.PI * 2); c.stroke()
                            }
                            c.globalAlpha = 1
                            c.fillStyle = (d.connected || sel || pulled) ? Colors.wallAccent
                                         : (hov ? Colors.fg : Colors.label2)
                            c.beginPath(); c.arc(p.x, p.y, rad, 0, Math.PI * 2); c.fill()

                            const strong = hov || sel || d.connected || pulled
                            c.globalAlpha = strong ? 1 : 0.55
                            c.fillStyle = strong ? Colors.fg : Colors.label2
                            const label = d.name.length > 14 ? d.name.slice(0, 13) + "…" : d.name
                            c.fillText(label, p.x, p.y < cy ? p.y - rad - 9 : p.y + rad + 17)
                        }
                        c.globalAlpha = 1
                    }

                    Timer {
                        interval: 33
                        running: root.opened
                        repeat: true
                        onTriggered: sky.requestPaint()
                    }
                }

                // Drag / click surface
                MouseArea {
                    id: drag
                    anchors.fill: parent
                    hoverEnabled: true
                    property real originX: 0
                    property real originY: 0
                    property bool moved: false

                    cursorShape: sky.dragging ? Qt.ClosedHandCursor
                               : (sky.hovered >= 0 ? Qt.OpenHandCursor : Qt.ArrowCursor)

                    onPositionChanged: (m) => {
                        if (sky.dragging) sky.updateDrag(m.x, m.y)
                        else sky.hovered = sky.hitTest(m.x, m.y)
                    }
                    onExited: if (!sky.dragging) sky.hovered = -1
                    onPressed: (m) => {
                        const i = sky.hitTest(m.x, m.y)
                        if (i >= 0) sky.beginDrag(i, m.x, m.y)
                    }
                    onReleased: sky.endDrag()
                    onCanceled: sky.cancelDrag()
                    onClicked: (m) => {
                        if (sky.hitTest(m.x, m.y) < 0) {
                            root.selectedId = ""
                            root.needPassword = false
                        }
                    }
                }

                // This computer (laptop or PC icon), in the middle
                G2Rect {
                    id: pulse
                    anchors.centerIn: parent
                    width: 84; height: 84; radius: Theme.r(42)
                    color: Colors.wallAccent
                    opacity: 0
                    visible: root.linkedId !== ""
                    ParallelAnimation {
                        loops: Animation.Infinite; running: root.linkedId !== ""
                        NumberAnimation { target: pulse; property: "scale"; from: 1; to: 1.8; duration: Motion.panel(1600); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                        NumberAnimation { target: pulse; property: "opacity"; from: 0.28; to: 0; duration: Motion.panel(1600) }
                    }
                }
                G2Rect {
                    id: hub
                    anchors.centerIn: parent
                    width: 84; height: 84; radius: Theme.r(42)
                    color: Colors.surface2
                    SequentialAnimation on scale {
                        loops: Animation.Infinite; running: root.opened
                        NumberAnimation { to: 1.04; duration: Motion.panel(1800); easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: Motion.panel(1800); easing.type: Easing.InOutSine }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: root.isLaptop ? "󰌢" : "󰟀"; color: Colors.fg
                        font.family: Appearance.font; font.pixelSize: 42
                    }
                }
            }

            // ── Slide-up detail bar (only while something is selected) ──
            G2Rect {
                id: detail
                property bool shown: root.selectedId !== ""
                property bool reveal: false
                anchors { left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 22 }
                height: 68
                radius: Theme.r(28)
                color: Colors.surface2
                y: shown ? body.height - height - 22 : body.height + 10
                opacity: shown ? 1 : 0
                Behavior on y { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on opacity { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 24
                    anchors.rightMargin: 14
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: root.selectedName
                            color: Colors.fg; elide: Text.ElideRight
                            font.family: Appearance.font; font.pixelSize: 16; font.bold: true
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.message || root.selectedId
                            color: root.message === "Connected" ? Colors.wallAccent : Colors.label2
                            elide: Text.ElideRight
                            font.family: Appearance.font; font.pixelSize: 11
                        }
                    }

                    TextField {
                        id: pwField
                        visible: root.needPassword
                        Layout.preferredWidth: 210
                        Layout.preferredHeight: 40
                        placeholderText: "Wi-Fi password"
                        placeholderTextColor: Colors.label2
                        color: Colors.fg
                        leftPadding: 16
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Appearance.font
                        echoMode: detail.reveal ? TextInput.Normal : TextInput.Password
                        background: G2Rect { radius: Theme.r(20); color: Colors.bg }
                        onAccepted: { root.connectSelected(text); text = "" }
                        onVisibleChanged: if (visible) forceActiveFocus()
                    }
                    Text {
                        visible: root.needPassword
                        text: detail.reveal ? "󰈈" : "󰈉"
                        color: Colors.label2
                        font.family: Appearance.font; font.pixelSize: 18
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                                    onClicked: detail.reveal = !detail.reveal }
                    }

                    Button {
                        visible: !(root.mode === "wifi" && root.selectedConnected)
                        enabled: !root.busy
                        Layout.preferredWidth: 116
                        Layout.preferredHeight: 40
                        text: root.busy ? "…" : (root.selectedConnected ? "Disconnect" : "Connect")
                        onClicked: { root.primaryAction(pwField.text); pwField.text = "" }
                        background: G2Rect { radius: Theme.r(20); color: Colors.wallAccent; opacity: parent.hovered ? 1 : 0.88 }
                        contentItem: Text {
                            text: parent.text; color: Colors.bg
                            font.family: Appearance.font; font.bold: true
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
        }
        }
        Shortcut { sequence: "Escape"; onActivated: root.opened = false }
        Shortcut { sequence: "X"; onActivated: root.opened = false }
    }
}
