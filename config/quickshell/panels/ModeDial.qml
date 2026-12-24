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

// Mode switcher: Default / Do Not Disturb / Focus as a three-petal wheel.
// SUPER+G opens it, SUPER+SHIFT+G cycles. Always loaded so the `mode` IPC target exists.
Scope {
    id: root

    property bool opened: false
    property bool windowVisible: false
    property int selected: 0

    readonly property var modes: [
        { id: "dnd",     label: "Do Not Disturb", glyph: "󰂛", tone: Colors.wallAccent },
        { id: "focus",   label: "Focus",   glyph: "󰋱", tone: Colors.wallAccent }
    ]
    function currentIndex() {
        const m = Preferences.uiMode
        return m === "dnd" ? 0 : (m === "focus" ? 1 : 0)
    }

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    function open() { closeTimer.stop(); selected = currentIndex(); windowVisible = true; opened = true }
    function close() { opened = false; closeTimer.restart() }
    function pick(i) {
        const id = modes[i].id
        close()
        // picking the mode that is already on switches back to Default
        Preferences.setMode(Preferences.uiMode === id ? "active" : id)
    }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }

    IpcHandler {
        target: "mode"
        function dial(): void { if (root.opened) root.close(); else root.open() }
        function set(name: string): void { Preferences.setMode(name === "default" ? "active" : name) }
        function cycle(): void { Preferences.cycleMode() }
        function current(): string { return Preferences.uiMode }
    }

    PanelWindow {
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:modedial"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            anchors.fill: parent
            focus: root.opened
            Keys.onEscapePressed: root.close()
            Keys.onLeftPressed: root.selected = (root.selected + 1) % 2
            Keys.onRightPressed: root.selected = (root.selected + 1) % 2
            Keys.onTabPressed: root.selected = (root.selected + 1) % 2
            Keys.onReturnPressed: root.pick(root.selected)
            Keys.onEnterPressed: root.pick(root.selected)
            Keys.onPressed: event => {
                if (event.key >= Qt.Key_1 && event.key <= Qt.Key_2) { root.pick(event.key - Qt.Key_1); event.accepted = true }
            }

            Rectangle { anchors.fill: parent; color: "black"; opacity: Look.scrim * root.reveal
                MouseArea { anchors.fill: parent; onClicked: root.close() } }

            SlideSurface { target: popCard; pad: 16; extra: 80; edge: "right" }

            Item {
                id: popCard
                x: BarSettings.slide ? parent.width - width + (1 - root.reveal) * (width + 80) : (parent.width - width) / 2
                y: (parent.height - height) / 2
                width: 400; height: 400
                opacity: BarSettings.slide ? 1 : Math.min(1, root.reveal * 1.8)
                scale: BarSettings.slide ? 1 : 0.9 + 0.1 * root.reveal
                RadialMenu {
                    id: wheel
                    size: 400
                    reveal: BarSettings.slide ? 1 : root.reveal
                    title: "Mode"
                    subtitle: Preferences.uiMode === "default" ? "Default" : (Preferences.dnd ? "Do Not Disturb on" : "Focus on")
                    model: root.modes
                    onSelectedChanged: root.selected = wheel.selected
                    Binding { target: wheel; property: "selected"; value: root.selected }
                    onActivated: i => root.pick(i)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 16
                    width: BarSettings.slide ? parent.width : 520
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    lineHeight: 1.5
                    text: Look.micro("Do Not Disturb · calm and solid\nFocus · timer, notes, apps\nPick the active one again to turn it off")
                    color: Look.inkDim
                    font.family: Appearance.font
                    font.pixelSize: Look.microSize
                    font.letterSpacing: Look.microSpacing
                }
            }
        }
    }
}
