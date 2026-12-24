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

// Focus hub: Pomodoro timer, Obsidian notes, file search, study stats. One window, a pill rail
// on the left (the sidebar from the references) and a large soft card on the right.
//   qs ipc call focushub toggle | open | close | tab timer|notes|files|stats | startstop
// The timer itself lives in FocusState and keeps running while this window is closed.
Scope {
    id: root

    property bool opened: false
    property bool windowVisible: false
    property int tab: 0

    readonly property var tabs: [
        { id: "timer", label: "Timer", glyph: "󱎫" },
        { id: "notes", label: "Notes", glyph: "󰠮" },
        { id: "files", label: "Files", glyph: "󰉋" },
        { id: "stats", label: "Stats", glyph: "󰄪" }
    ]

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    onOpenedChanged: ShellState.hubOpen = opened
    function open(i) { closeTimer.stop(); if (i !== undefined) tab = i; windowVisible = true; opened = true }
    function close() { opened = false; closeTimer.restart() }
    function toggle() { if (opened) close(); else open() }
    function openTab(name) {
        for (let i = 0; i < tabs.length; i++) if (tabs[i].id === name) { open(i); return }
        open()
    }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }

    IpcHandler {
        target: "focushub"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
        function tab(name: string): void { root.openTab(name) }
        function startstop(): void { FocusState.toggle() }
    }

    PanelWindow {
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:focushub"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.opened
            Keys.onEscapePressed: root.close()
            Keys.onPressed: event => {
                if (event.modifiers & Qt.ControlModifier) {
                    if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4) { root.tab = event.key - Qt.Key_1; event.accepted = true }
                    else if (event.key === Qt.Key_Space) { FocusState.toggle(); event.accepted = true }
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: Look.scrim * root.reveal
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            SlideSurface { target: shell; pad: 14; edge: BarSettings.slideEdge }

            Item {
                id: shell
                x: (parent.width - width) / 2
                y: !BarSettings.slide ? (parent.height - height) / 2
                    : BarSettings.slideEdge === "bottom" ? parent.height - height - 14 + (1 - root.reveal) * (height + 40)
                    : 14 + (root.reveal - 1) * (height + 60)
                width: Math.min(parent.width - 48, 980)
                height: Math.min(parent.height - 48, 660)
                opacity: BarSettings.slide ? 1 : Math.min(1, root.reveal * 1.7)
                scale: BarSettings.slide ? 1 : 0.95 + 0.05 * root.reveal
                transformOrigin: Item.Center

                // ---- rail: a tall pill with the four tabs ----------------------------------
                Rectangle {
                    id: rail
                    width: 76
                    anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left
                    radius: width / 2
                    color: Look.card

                    // status disc: the running timer, tap to start / pause
                    Rectangle {
                        id: disc
                        width: 48; height: 48; radius: 24
                        anchors.top: parent.top; anchors.topMargin: 14
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: FocusState.running ? Look.accent : Look.tonalHot
                        Behavior on color { ColorAnimation { duration: Motion.panel(200) } }
                        SequentialAnimation on scale {
                            running: FocusState.running && root.opened
                            loops: Animation.Infinite
                            NumberAnimation { to: 1.07; duration: Motion.loop(1100); easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1.0; duration: Motion.loop(1100); easing.type: Easing.InOutSine }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: FocusState.running ? "󰏤" : "󰐊"
                            color: FocusState.running ? Look.pillOnInk : Look.ink
                            font.pixelSize: 20
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: FocusState.toggle() }
                    }
                    Text {
                        anchors.top: disc.bottom; anchors.topMargin: 6
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: FocusState.running || !FocusState.untouched ? FocusState.display : ""
                        color: Look.inkDim; font.family: Appearance.font; font.pixelSize: 11
                    }

                    Column {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 14
                        spacing: 10
                        Repeater {
                            model: root.tabs
                            delegate: Rectangle {
                                id: tabBtn
                                required property var modelData
                                required property int index
                                readonly property bool on: root.tab === index
                                width: 52; height: 52
                                radius: on ? Theme.r(20) : width / 2
                                color: on ? Look.pillOn : (tma.containsMouse ? Look.tonalHot : "transparent")
                                Behavior on color { ColorAnimation { duration: Motion.panel(140) } }
                                Behavior on radius { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.glyph
                                    color: tabBtn.on ? Look.pillOnInk : Look.inkDim
                                    font.pixelSize: 21
                                }
                                MouseArea { id: tma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.tab = tabBtn.index }
                            }
                        }
                    }

                    Rectangle {
                        width: 44; height: 44; radius: 22
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 14
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: cma.containsMouse ? Look.tonalHot : "transparent"
                        Text { anchors.centerIn: parent; text: "󰅖"; color: Look.inkDim; font.pixelSize: 18 }
                        MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
                    }
                }

                // ---- content card ------------------------------------------------------------
                Rectangle {
                    id: card
                    anchors.left: rail.right; anchors.leftMargin: 14
                    anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                    radius: Look.rCard
                    color: Look.card

                    Text {
                        id: title
                        anchors.top: parent.top; anchors.topMargin: 26
                        anchors.left: parent.left; anchors.leftMargin: 30
                        text: Look.micro(root.tabs[root.tab].label, root.tab + 1)
                        color: Look.inkFaint
                        font.family: Appearance.font; font.pixelSize: Look.microSize; font.letterSpacing: Look.microSpacing
                    }
                    Text {
                        anchors.top: parent.top; anchors.topMargin: 26
                        anchors.right: parent.right; anchors.rightMargin: 30
                        visible: card.width > 640
                        text: Look.micro("Esc close  ·  Ctrl+1-4 tabs  ·  Ctrl+Space timer")
                        color: Look.inkFaint
                        font.family: Appearance.font; font.pixelSize: 10; font.letterSpacing: Look.microSpacing
                    }

                    Item {
                        id: pages
                        anchors.fill: parent
                        anchors.topMargin: 58; anchors.leftMargin: 30; anchors.rightMargin: 30; anchors.bottomMargin: 26
                        clip: true

                        FocusTimerPage {
                            anchors.fill: parent
                            opacity: root.tab === 0 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260) } }
                            transform: Translate {
                                x: root.tab === 0 ? 0 : (root.tab > 0 ? -24 : 24)
                                Behavior on x { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                            }
                        }
                        FocusNotesPage {
                            anchors.fill: parent
                            active: root.opened && root.tab === 1
                            opacity: root.tab === 1 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260) } }
                            transform: Translate {
                                x: root.tab === 1 ? 0 : (root.tab > 1 ? -24 : 24)
                                Behavior on x { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                            }
                        }
                        FocusFilesPage {
                            anchors.fill: parent
                            active: root.opened && root.tab === 2
                            opacity: root.tab === 2 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260) } }
                            transform: Translate {
                                x: root.tab === 2 ? 0 : (root.tab > 2 ? -24 : 24)
                                Behavior on x { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                            }
                        }
                        FocusStatsPage {
                            anchors.fill: parent
                            active: root.opened && root.tab === 3
                            opacity: root.tab === 3 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260) } }
                            transform: Translate {
                                x: root.tab === 3 ? 0 : (root.tab > 3 ? -24 : 24)
                                Behavior on x { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                            }
                        }
                    }
                }
            }
        }
    }
}
