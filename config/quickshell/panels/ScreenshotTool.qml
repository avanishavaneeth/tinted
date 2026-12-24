import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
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

    property bool active: false
    property string mode: "region"       // region | screen
    property string pendingMode: ""
    property string pendingArg: ""

    // Saves to ~/Pictures/Screenshots, copies to the clipboard, shows a notification.
    readonly property string script: 'd="$HOME/Pictures/Screenshots"; mkdir -p "$d"; ' + 'f="$d/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"; ' + 'if [ "$1" = region ]; then grim -g "$2" "$f"; else grim -o "$2" "$f"; fi || exit 1; ' + 'wl-copy --type image/png < "$f" >/dev/null 2>&1; ' + 'notify-send -i "$f" "Screenshot saved" "$(basename "$f")" 2>/dev/null; exit 0'

    function start(m) {
        mode = m
        active = true
    }
    function cancel() {
        active = false
    }
    function shoot(kind, arg) {
        pendingMode = kind
        pendingArg = arg
        active = false          // overlay fades out first...
        delay.restart()         // ...then we capture, so it never shows up in the picture
    }

    Timer {
        id: delay
        interval: 320
        onTriggered: grim.running = true
    }

    Process {
        id: grim
        command: ["sh", "-c", root.script, "_", root.pendingMode, root.pendingArg]
    }

    IpcHandler {
        target: "screenshot"
        function region() { root.start("region") }
        function fullscreen() { root.start("screen") }
        function cancel() { root.cancel() }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            visible: root.active || shade.opacity > 0.01
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            property bool hasSel: false
            property bool dragging: false
            property real selX: 0
            property real selY: 0
            property real selW: 0
            property real selH: 0

            Shortcut {
                sequence: "Escape"
                enabled: root.active
                onActivated: root.cancel()
            }

            Shortcut {
                sequence: "X"
                enabled: root.active
                onActivated: root.cancel()
            }

            property bool armed: root.active
            onArmedChanged: {
                if (armed) {
                    hasSel = false
                    dragging = false
                }
            }

            function corners() {
                return [[selX, selY], [selX + selW, selY], [selX + selW, selY + selH], [selX, selY + selH]]
            }
            function confirm() {
                if (root.mode !== "region" || !hasSel || selW < 8 || selH < 8) return
                const g = Math.round(modelData.x + selX) + "," + Math.round(modelData.y + selY) + " "
                        + Math.round(selW) + "x" + Math.round(selH)
                root.shoot("region", g)
            }

            Item {
                id: shade
                anchors.fill: parent
                focus: true
                opacity: root.active ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Keys.onEscapePressed: root.cancel()
                Keys.onReturnPressed: win.confirm()
                Keys.onEnterPressed: win.confirm()

                // dim everything, leave the selection clear
                Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.4; visible: !win.hasSel }
                Rectangle { visible: win.hasSel; color: "#000000"; opacity: 0.4
                            x: 0; y: 0; width: parent.width; height: win.selY }
                Rectangle { visible: win.hasSel; color: "#000000"; opacity: 0.4
                            x: 0; y: win.selY + win.selH; width: parent.width; height: parent.height - y }
                Rectangle { visible: win.hasSel; color: "#000000"; opacity: 0.4
                            x: 0; y: win.selY; width: win.selX; height: win.selH }
                Rectangle { visible: win.hasSel; color: "#000000"; opacity: 0.4
                            x: win.selX + win.selW; y: win.selY; width: parent.width - x; height: win.selH }

                // whole-screen mode: highlight the screen
                G2Rect {
                    anchors.fill: parent
                    anchors.margins: 6
                    visible: root.mode === "screen"
                    color: "transparent"
                    radius: Theme.r(14)
                    border.width: 3
                    border.color: Colors.wallAccent
                }

                // Selection: drag a new area, drag a corner to resize, drag inside to move.
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    property string dragMode: "new"
                    property real ax: 0
                    property real ay: 0
                    property real ox: 0
                    property real oy: 0

                    function cornerAt(mx, my) {
                        const cs = win.corners()
                        for (let k = 0; k < 4; k++) {
                            if (Math.abs(mx - cs[k][0]) <= 18 && Math.abs(my - cs[k][1]) <= 18) return k
                        }
                        return -1
                    }

                    onPressed: (m) => {
                        if (root.mode !== "region") return
                        win.dragging = true
                        if (win.hasSel) {
                            const k = cornerAt(m.x, m.y)
                            if (k >= 0) {
                                const o = win.corners()[(k + 2) % 4]
                                ax = o[0]; ay = o[1]
                                dragMode = "corner"
                                return
                            }
                            if (m.x >= win.selX && m.x <= win.selX + win.selW
                                    && m.y >= win.selY && m.y <= win.selY + win.selH) {
                                ox = m.x - win.selX; oy = m.y - win.selY
                                dragMode = "move"
                                return
                            }
                        }
                        dragMode = "new"
                        ax = m.x; ay = m.y
                        win.hasSel = false
                        win.selX = m.x; win.selY = m.y; win.selW = 0; win.selH = 0
                    }
                    onPositionChanged: (m) => {
                        if (!pressed || root.mode !== "region") return
                        if (dragMode === "move") {
                            win.selX = Math.max(0, Math.min(width - win.selW, m.x - ox))
                            win.selY = Math.max(0, Math.min(height - win.selH, m.y - oy))
                            return
                        }
                        const x = Math.max(0, Math.min(width, m.x))
                        const y = Math.max(0, Math.min(height, m.y))
                        win.selX = Math.min(ax, x); win.selY = Math.min(ay, y)
                        win.selW = Math.abs(x - ax); win.selH = Math.abs(y - ay)
                        win.hasSel = true
                    }
                    onReleased: {
                        win.dragging = false
                        if (win.selW < 8 || win.selH < 8) win.hasSel = false
                    }
                    onDoubleClicked: win.confirm()
                    onClicked: {
                        if (root.mode === "screen") root.shoot("screen", win.modelData.name)
                    }
                }

                // ── Ropes: one from each screen corner to the matching selection corner ──
                Canvas {
                    id: ropeLayer
                    anchors.fill: parent
                    visible: win.hasSel
                    property var ropes: []
                    property bool seeded: false
                    readonly property int segs: 14

                    onVisibleChanged: seeded = false

                    function anchorPoints() {
                        return [[0, 0], [width, 0], [width, height], [0, height]]
                    }
                    function seed() {
                        const a = anchorPoints()
                        const b = win.corners()
                        const all = []
                        for (let k = 0; k < 4; k++) {
                            const pts = []
                            for (let i = 0; i <= segs; i++) {
                                const t = i / segs
                                const x = a[k][0] + (b[k][0] - a[k][0]) * t
                                const y = a[k][1] + (b[k][1] - a[k][1]) * t
                                pts.push({ x: x, y: y, px: x, py: y })
                            }
                            all.push(pts)
                        }
                        ropes = all
                        seeded = true
                    }
                    function step() {
                        const a = anchorPoints()
                        const b = win.corners()
                        for (let k = 0; k < 4; k++) {
                            const p = ropes[k]
                            const dist = Math.sqrt((b[k][0] - a[k][0]) * (b[k][0] - a[k][0])
                                                   + (b[k][1] - a[k][1]) * (b[k][1] - a[k][1]))
                            const seg = Math.max(1, dist * 1.1 / segs)
                            for (let i = 1; i < segs; i++) {
                                const q = p[i]
                                const vx = (q.x - q.px) * 0.985
                                const vy = (q.y - q.py) * 0.985
                                q.px = q.x; q.py = q.y
                                q.x += vx
                                q.y += vy + 0.55
                            }
                            p[0].x = a[k][0]; p[0].y = a[k][1]; p[0].px = a[k][0]; p[0].py = a[k][1]
                            p[segs].x = b[k][0]; p[segs].y = b[k][1]; p[segs].px = b[k][0]; p[segs].py = b[k][1]
                            for (let it = 0; it < 14; it++) {
                                for (let i = 0; i < segs; i++) {
                                    const p0 = p[i]
                                    const p1 = p[i + 1]
                                    const dx = p1.x - p0.x
                                    const dy = p1.y - p0.y
                                    const d = Math.sqrt(dx * dx + dy * dy) || 0.0001
                                    if (d <= seg) continue
                                    const diff = (d - seg) / d
                                    const w0 = i === 0 ? 0 : 1
                                    const w1 = i + 1 === segs ? 0 : 1
                                    const wt = w0 + w1
                                    if (wt === 0) continue
                                    p0.x += dx * diff * w0 / wt
                                    p0.y += dy * diff * w0 / wt
                                    p1.x -= dx * diff * w1 / wt
                                    p1.y -= dy * diff * w1 / wt
                                }
                            }
                        }
                    }

                    onPaint: {
                        const c = getContext("2d")
                        c.clearRect(0, 0, width, height)
                        if (!win.hasSel) return
                        if (!seeded) seed()
                        step()
                        step()
                        c.lineCap = "round"
                        c.lineJoin = "round"
                        for (let k = 0; k < 4; k++) {
                            const p = ropes[k]
                            c.strokeStyle = Colors.wallAccent
                            c.beginPath()
                            c.moveTo(p[0].x, p[0].y)
                            for (let i = 1; i <= segs; i++) c.lineTo(p[i].x, p[i].y)
                            c.globalAlpha = 0.18
                            c.lineWidth = 7
                            c.stroke()
                            c.globalAlpha = 0.9
                            c.lineWidth = 2.2
                            c.stroke()
                        }
                        // pins on the screen corners, grab handles on the selection corners
                        const a = anchorPoints()
                        const b = win.corners()
                        c.globalAlpha = 1
                        for (let k = 0; k < 4; k++) {
                            c.fillStyle = Colors.label2
                            c.beginPath(); c.arc(a[k][0], a[k][1], 5, 0, Math.PI * 2); c.fill()
                            c.fillStyle = Colors.wallAccent
                            c.beginPath(); c.arc(b[k][0], b[k][1], 8, 0, Math.PI * 2); c.fill()
                            c.fillStyle = Colors.bg
                            c.beginPath(); c.arc(b[k][0], b[k][1], 3.2, 0, Math.PI * 2); c.fill()
                        }
                    }

                    Timer {
                        interval: 16
                        repeat: true
                        running: win.hasSel && root.active
                        onTriggered: ropeLayer.requestPaint()
                    }
                }

                // selection frame + size badge
                G2Rect {
                    visible: win.hasSel
                    x: win.selX; y: win.selY; width: win.selW; height: win.selH
                    color: "transparent"
                    radius: Theme.r(3)
                    border.width: 2
                    border.color: Colors.wallAccent
                }
                G2Rect {
                    visible: win.hasSel
                    height: 26; radius: Theme.r(13)
                    width: sizeText.implicitWidth + 24
                    color: Colors.bg
                    x: Math.max(8, Math.min(parent.width - width - 8, win.selX))
                    y: win.selY > 40 ? win.selY - 34 : win.selY + 8
                    Text {
                        id: sizeText
                        anchors.centerIn: parent
                        text: Math.round(win.selW) + " × " + Math.round(win.selH)
                        color: Colors.fg
                        font.family: Appearance.font; font.pixelSize: 12
                    }
                }

                // hint before you start dragging
                G2Rect {
                    visible: !win.hasSel && !win.dragging
                    anchors.centerIn: parent
                    height: 40; radius: Theme.r(20)
                    width: hint.implicitWidth + 36
                    color: Colors.bg
                    Text {
                        id: hint
                        anchors.centerIn: parent
                        text: root.mode === "region" ? "Drag to select an area  ·  Esc to cancel"
                                                     : "Click to capture this screen  ·  Esc to cancel"
                        color: Colors.fg
                        font.family: Appearance.font; font.pixelSize: 13
                    }
                }

                // top toolbar: mode switch
                SlideSurface { target: toolbar; edge: "top" }

                G2Rect {
                    id: toolbar
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: !BarSettings.slide ? 28 : toolbar.away || win.dragging ? -80 : 0 }
                    property bool away: true
                    Component.onCompleted: Qt.callLater(() => toolbar.away = false)
                    Behavior on anchors.topMargin { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    width: toolRow.implicitWidth + 16
                    height: 52; radius: Theme.r(26)
                    color: BarSettings.slide ? "transparent" : Surface.fill(M3.surfaceContainerHigh)
                    opacity: win.dragging || (BarSettings.slide && toolbar.away) ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Row {
                        id: toolRow
                        anchors.centerIn: parent
                        spacing: 6
                        Repeater {
                            model: [{ k: "region", t: "Region" }, { k: "screen", t: "Screen" }]
                            delegate: G2Rect {
                                required property var modelData
                                width: 92; height: 38; radius: Theme.r(19)
                                color: root.mode === modelData.k ? M3.primaryContainer : "transparent"
                                Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.t
                                    color: root.mode === modelData.k ? M3.primaryContainerText : M3.surfaceText
                                    font.family: Appearance.font; font.pixelSize: 13; font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.mode = modelData.k
                                        win.hasSel = false
                                    }
                                }
                            }
                        }
                        G2Rect {
                            width: 38; height: 38; radius: Theme.r(19)
                            color: Colors.surface2
                            Text { anchors.centerIn: parent; text: "✕"; color: Colors.fg; font.pixelSize: 14 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.cancel() }
                        }
                    }
                }

                // capture / cancel, floating under the selection
                G2Rect {
                    visible: win.hasSel && !win.dragging && root.mode === "region"
                    width: confirmRow.implicitWidth + 16
                    height: 48; radius: Theme.r(24)
                    color: Colors.bg
                    x: Math.max(8, Math.min(parent.width - width - 8, win.selX + win.selW / 2 - width / 2))
                    y: (win.selY + win.selH + 12 + height > parent.height - 8)
                       ? win.selY + win.selH - height - 12 : win.selY + win.selH + 12
                    Row {
                        id: confirmRow
                        anchors.centerIn: parent
                        spacing: 6
                        G2Rect {
                            width: 112; height: 36; radius: Theme.r(18)
                            color: Colors.wallAccent
                            Text { anchors.centerIn: parent; text: "Capture ⏎"; color: Colors.bg
                                   font.family: Appearance.font; font.pixelSize: 13; font.bold: true }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.confirm() }
                        }
                        G2Rect {
                            width: 84; height: 36; radius: Theme.r(18)
                            color: Colors.surface2
                            Text { anchors.centerIn: parent; text: "Cancel"; color: Colors.fg
                                   font.family: Appearance.font; font.pixelSize: 13 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.cancel() }
                        }
                    }
                }
            }
        }
    }
}
