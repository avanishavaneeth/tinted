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

    property bool opened: false
    property bool windowVisible: false
    property string armed: ""
    property int selected: 0
    property real armLeft: 0

    property int battery: -1
    property bool charging: false
    readonly property bool batteryCritical: battery >= 0 && battery <= 15 && !charging

    readonly property var actions: [
        { id: "lock", label: "Lock", glyph: "󰌾", verb: "lock", confirm: false },
        { id: "sleep", label: "Sleep", glyph: "󰒲", verb: "suspend", confirm: false },
        { id: "restart", label: "Restart", glyph: "󰜉", verb: "reboot", confirm: true },
        { id: "shutdown", label: "Shut down", glyph: "󰐥", verb: "poweroff", confirm: true }
    ]

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    function open() {
        closeTimer.stop()
        armed = ""
        selected = 0
        windowVisible = true
        opened = true
        batQuery.running = true
    }

    function close() {
        opened = false
        armed = ""
        armTimer.stop()
        armAnim.stop()
        armLeft = 0
        closeTimer.restart()
    }

    function toggle() { if (opened) close(); else open() }

    function run(i) {
        const action = actions[i]
        if (action.confirm && armed !== action.id) {
            armed = action.id
            armTimer.restart()
            armAnim.restart()
            return
        }
        close()
        // Lock uses the shell's own lock screen; if that is not loaded, logind -> hypridle -> lock_cmd takes over.
        const cmd = action.id === "lock" ? "qs ipc call lock lock || loginctl lock-session" : "systemctl " + action.verb
        Quickshell.execDetached(["sh", "-c", "sleep 0.35; " + cmd])
    }

    function batGlyph() {
        if (charging) return "󰂄"
        if (battery < 0) return "󰂑"
        if (battery <= 15) return "󰂃"
        if (battery <= 30) return "󰁻"
        if (battery <= 50) return "󰁽"
        if (battery <= 80) return "󰂀"
        return "󰁹"
    }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }
    Timer { id: armTimer; interval: 3000; onTriggered: root.armed = "" }
    NumberAnimation { id: armAnim; target: root; property: "armLeft"; from: 1; to: 0; duration: Motion.panel(3000); easing.type: Easing.Linear }

    Process {
        id: batQuery
        command: ["sh", "-c",
            'cap=""; st=""; '
            + 'for d in /sys/class/power_supply/BAT* /sys/class/power_supply/bat*; do '
            + '  [ -f "$d/capacity" ] || continue; '
            + '  cap=$(cat "$d/capacity" 2>/dev/null); '
            + '  st=$(cat "$d/status" 2>/dev/null); break; '
            + 'done; echo "${cap:-}"; echo "${st:-}"']
        running: false
        stdout: StdioCollector { id: batOut }
        onExited: {
            const lines = batOut.text.trim().split("\n")
            const cap = parseInt(lines[0])
            root.battery = isNaN(cap) ? -1 : Math.max(0, Math.min(100, cap))
            const st = (lines[1] || "").trim().toLowerCase()
            root.charging = st.indexOf("charg") >= 0 && st.indexOf("discharg") < 0
        }
    }
    Timer {
        interval: 4000
        running: root.opened
        repeat: true
        onTriggered: if (!batQuery.running) batQuery.running = true
    }

    IpcHandler {
        target: "powermenu"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    PanelWindow {
        id: panel
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:powermenu"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.opened

            Keys.onEscapePressed: root.close()
            Keys.onLeftPressed: root.selected = (root.selected + root.actions.length - 1) % root.actions.length
            Keys.onRightPressed: root.selected = (root.selected + 1) % root.actions.length
            Keys.onTabPressed: root.selected = (root.selected + 1) % root.actions.length
            Keys.onReturnPressed: root.run(root.selected)
            Keys.onEnterPressed: root.run(root.selected)
            Keys.onSpacePressed: root.run(root.selected)
            Keys.onPressed: event => {
                if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + root.actions.length) {
                    root.selected = event.key - Qt.Key_1
                    root.run(root.selected)
                    event.accepted = true
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: Look.scrim * root.reveal
            }
            MouseArea { anchors.fill: parent; onClicked: root.close() }

            // Petal wheel (see RadialMenu.qml): hover or arrow keys pick a petal, click or Enter runs it.
            // Restart and Shut down arm first and need a second click, as before.
            SlideSurface { target: card; pad: 16; extra: root.battery >= 0 ? 42 : 0; edge: "right" }

            Item {
                id: card
                x: BarSettings.slide ? parent.width - width + (1 - root.reveal) * (width + 80) : (parent.width - width) / 2
                y: (parent.height - height) / 2
                width: 470
                height: 470
                opacity: BarSettings.slide ? 1 : Math.min(1, root.reveal * 1.8)
                scale: BarSettings.slide ? 1 : 0.9 + 0.1 * root.reveal
                MouseArea { anchors.fill: parent }

                RadialMenu {
                    id: wheel
                    size: 470
                    reveal: BarSettings.slide ? 1 : root.reveal
                    title: "Power"
                    subtitle: root.battery >= 0 ? root.battery + "%" : ""
                    armed: root.armed
                    model: root.actions.map(a => ({
                        id: a.id, label: a.label, glyph: a.glyph,
                        tone: a.id === "shutdown" ? "#e5484d" : (a.id === "restart" ? "#f2802a" : Colors.wallAccent)
                    }))
                    Binding { target: wheel; property: "selected"; value: root.selected }
                    onSelectedChanged: root.selected = wheel.selected
                    onActivated: i => root.run(i)
                }

                // battery chip (kept): sits under the wheel
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 14
                    height: 28
                    width: batRow.implicitWidth + 22
                    radius: height / 2
                    color: root.batteryCritical ? "#e5484d"
                        : (root.charging ? Qt.alpha(Colors.wallAccent, 0.25) : Look.tonal)
                    visible: root.battery >= 0
                    Row {
                        id: batRow
                        anchors.centerIn: parent
                        spacing: 7
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.batGlyph()
                            color: root.batteryCritical ? "#fff" : (root.charging ? Colors.wallAccent : Colors.fg)
                            font.pixelSize: 13
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.battery + "%" + (root.charging ? " · charging" : (root.batteryCritical ? " · critical" : ""))
                            color: root.batteryCritical ? "#fff" : Colors.fg
                            font.family: Appearance.font
                            font.pixelSize: 11
                        }
                    }
                }

                // confirm countdown + hint
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 58
                    height: 3
                    radius: 2
                    width: 160 * root.armLeft
                    color: "#fff"
                    opacity: root.armed.length ? 0.8 : 0
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 68
                    text: root.armed.length
                        ? "Click again to confirm  ·  Esc to cancel"
                        : "← → choose  ·  1 2 3 4 quick  ·  Enter select  ·  Esc close"
                    color: Look.inkDim
                    font.family: Appearance.font
                    font.pixelSize: 11
                    font.letterSpacing: 0.4
                }
            }
        }
    }
}
