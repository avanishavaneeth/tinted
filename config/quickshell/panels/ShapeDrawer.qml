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

// ShapeDrawer - one place to change the corner shape of the whole shell.
//   qs ipc call shapedrawer toggle | open | close
// Theme.setShape / Theme.setShapeScale update every panel live, then call
// `themectl.py shape` which saves it to theme.json and restyles Rofi.
Scope {
    id: root

    property bool opened: false
    property bool windowVisible: false

    readonly property var shapes: [
        { id: "sharp",   label: "Sharp",   preview: 0 },
        { id: "soft",    label: "Soft",    preview: 7 },
        { id: "default", label: "Default", preview: 14 },
        { id: "round",   label: "Round",   preview: 21 },
        { id: "pill",    label: "Pill",    preview: 22 }
    ]

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    function open() { closeTimer.stop(); windowVisible = true; opened = true }
    function close() { opened = false; closeTimer.restart() }
    function toggle() { if (opened) close(); else open() }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }

    IpcHandler {
        target: "shapedrawer"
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
        WlrLayershell.namespace: "quickshell:shapedrawer"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.opened

            Keys.onEscapePressed: root.close()
            Keys.onLeftPressed: Theme.cycleShape(-1)
            Keys.onRightPressed: Theme.cycleShape(1)
            Keys.onReturnPressed: root.close()
            Keys.onPressed: event => {
                if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + root.shapes.length) {
                    Theme.setShape(root.shapes[event.key - Qt.Key_1].id)
                    event.accepted = true
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: Look.scrim * root.reveal
            }
            MouseArea { anchors.fill: parent; onClicked: root.close() }

            SlideSurface { target: card; edge: "right" }

            G2Rect {
                id: card
                x: BarSettings.slide ? parent.width - width + (1 - root.reveal) * (width + 80) : (parent.width - width) / 2
                y: (parent.height - height) / 2
                width: root.shapes.length * 100 + (root.shapes.length - 1) * 12 + 2 * 24
                height: 262
                radius: Theme.r(28)
                color: BarSettings.slide ? "transparent" : Surface.fill(M3.surfaceContainer)
                border.width: BarSettings.slide ? 0 : Preferences.bw(Surface.borderWidth)
                border.color: Surface.border
                opacity: BarSettings.slide ? 1 : Math.min(1, root.reveal * 1.8) * 0.99
                scale: BarSettings.slide || spawn.active ? 1 : 0.85 + 0.15 * root.reveal
                transform: [
                    Scale { origin.x: card.width / 2; origin.y: card.height / 2; xScale: BarSettings.slide ? 1 : spawn.sx; yScale: BarSettings.slide ? 1 : spawn.sy },
                    Translate { x: BarSettings.slide ? 0 : spawn.dx; y: BarSettings.slide ? 0 : spawn.dy }
                ]
                BarSpawn { id: spawn; card: card; reveal: root.reveal }

                MouseArea { anchors.fill: parent }

                Text {
                    x: 24; y: 20
                    text: "SHAPE"
                    color: Colors.label2
                    font.family: Appearance.font
                    font.pixelSize: 11
                    font.letterSpacing: 1.5
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 20
                    text: Theme.shapeName === "custom" ? "custom  ·  " + Theme.shapeScale.toFixed(2) + "×" : Theme.shapeName
                    color: Colors.label2
                    font.family: Appearance.font
                    font.pixelSize: 11
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 22
                    y: 14
                    text: "×"
                    color: closeArea.containsMouse ? Colors.fg : Colors.label2
                    font.pixelSize: 24
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }

                Row {
                    x: 24
                    y: 52
                    spacing: 12
                    Repeater {
                        model: root.shapes
                        delegate: G2Rect {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property bool picked: Theme.shapeName === modelData.id

                            width: 100
                            height: 112
                            radius: area.pressed ? Theme.r(12) : Theme.r(20)
                            color: picked ? M3.primaryContainer : M3.surfaceContainerHigh
                            Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                            StateLayer { radius: tile.radius; hovered: area.containsMouse; pressed: area.pressed }

                            // little square that shows what this setting does to a corner
                            G2Rect {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 20
                                width: 46
                                height: 46
                                radius: tile.modelData.preview
                                color: tile.picked ? Colors.wallAccent : "transparent"
                                border.width: Preferences.bw(2)
                                border.color: Colors.wallAccent
                                Behavior on color { ColorAnimation { duration: Motion.panel(180) } }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 78
                                text: tile.modelData.label
                                color: tile.picked ? Colors.fg : Colors.label2
                                font.family: Appearance.font
                                font.pixelSize: 12
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 10
                                text: tile.index + 1
                                color: Colors.label2
                                opacity: 0.7
                                font.family: Appearance.font
                                font.pixelSize: 11
                            }

                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Theme.setShape(tile.modelData.id)
                            }
                        }
                    }
                }

                // fine-tune slider: drag anywhere on the bar (0 = square, 3 = very round)
                Text {
                    x: 24
                    y: 184
                    text: "Fine tune"
                    color: Colors.label2
                    font.family: Appearance.font
                    font.pixelSize: 11
                }
                Item {
                    id: slider
                    x: 24
                    y: 204
                    width: card.width - 48
                    height: 28

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 6
                        radius: 3
                        color: Colors.surface2
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: slider.width * Math.min(1, Theme.shapeScale / 3)
                        height: 6
                        radius: 3
                        color: Colors.wallAccent
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: slider.width * Math.min(1, Theme.shapeScale / 3) - width / 2
                        width: sliderArea.pressed ? 22 : 18
                        height: width
                        radius: width / 2
                        color: Colors.wallAccent
                        Behavior on width { NumberAnimation { duration: Motion.panel(120) } }
                    }
                    MouseArea {
                        id: sliderArea
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        function set(mx) { Theme.setShapeScale(Math.max(0, Math.min(1, (mx - 6) / slider.width)) * 3) }
                        onPressed: mouse => set(mouse.x)
                        onPositionChanged: mouse => { if (pressed) set(mouse.x) }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - 24
                    text: "← → cycle  ·  1–5 pick  ·  Esc close"
                    color: Colors.label2
                    font.family: Appearance.font
                    font.pixelSize: 10
                }
            }
        }
    }
}
