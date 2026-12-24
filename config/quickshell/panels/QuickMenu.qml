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

// Quick menu: a round dial of shortcuts with a fan of actions for the highlighted one.
// Look: black disc, rounded petals (the petal wheel), numbered 01-08 and labels around the rim,
// with the actions wrapped around the outside. Outlined line icons.
//   SUPER + middle click  ->  qs ipc call quickmenu toggle
// Hover a ring item (or scroll / use arrow keys / press 1-8), click it or a fanned action to run it.
// Everything it launches already exists: file search, app launcher, Wi-Fi panel, panels, settings, power.
Scope {
    id: root

    property bool opened: false
    property bool windowVisible: false
    property int selected: 0

    function ipc(target, fn, arg) {
        const c = ["qs", "ipc", "call", target, fn]
        if (arg !== undefined) c.push(arg)
        return c
    }
    readonly property string launcher: "bash ~/.config/hypr/Scripts/launcher.sh "

    // each sub-action: { t: label, cmd: [argv] } or { t, fn: function }
    readonly property var items: [
        { label: "Files", icon: "folder", subs: [
            { t: "Browse & recent files", cmd: ipc("focushub", "tab", "files") },
            { t: "Quick notes",           cmd: ipc("focushub", "tab", "notes") },
            { t: "Open Obsidian",         cmd: ["python3", FocusState.script, "note-open"] } ] },
        { label: "Search", icon: "search", subs: [
            { t: "Search files and web",  cmd: ipc("focushub", "tab", "files") },
            { t: "Apps",                  cmd: ["bash", "-c", root.launcher + "drun"] },
            { t: "Run a command",         cmd: ["bash", "-c", root.launcher + "run"] } ] },
        { label: "Wi-Fi", icon: "wifi", subs: [
            { t: "Wi-Fi and Bluetooth",   cmd: ipc("connectionpanel", "toggle") } ] },
        { label: "Focus", icon: "timer", subs: [
            { t: "Pomodoro timer",        cmd: ipc("focushub", "tab", "timer") },
            { t: "Start / pause",         cmd: ipc("focushub", "startstop") },
            { t: "Study stats",           cmd: ipc("focushub", "tab", "stats") },
            { t: "Pomodoro widget",       cmd: ipc("desktopwidgets", "add", "focus") },
            { t: "Do Not Disturb",        fn: () => Preferences.setMode(Preferences.dnd ? "active" : "dnd") } ] },
        { label: "Panels", icon: "panels", subs: [
            { t: "Clock and weather",     cmd: ipc("clockdrawer", "toggle") },
            { t: "Notifications",         cmd: ipc("notifications", "toggle") },
            { t: "Clipboard",             cmd: ipc("clipboard", "toggle") },
            { t: "Music",                 cmd: ipc("musicwidget", "toggle") } ] },
        { label: "Capture", icon: "capture", subs: [
            { t: "Screenshot a region",   cmd: ipc("screenshot", "region") },
            { t: "Wallpapers",            cmd: ipc("wallpaper", "toggle") } ] },
        { label: "Settings", icon: "settings", subs: [
            { t: "Settings",              cmd: ipc("settings", "toggle") },
            { t: "Weather",               cmd: ipc("settings", "page", "weather") },
            { t: "Keybinds",              cmd: ipc("settings", "page", "keybinds") } ] },
        { label: "Power", icon: "power", subs: [
            { t: "Power menu",            cmd: ipc("powermenu", "toggle") },
            { t: "Lock screen",           cmd: ipc("lock", "lock") } ] }
    ]
    readonly property int count: items.length

    // Focus mode uses a slightly smaller dial.
    readonly property bool lean: Preferences.focusMode
    readonly property real discSize: lean ? 540 : 620

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    function open() { closeTimer.stop(); selected = 0; windowVisible = true; opened = true }
    function close() { opened = false; closeTimer.restart() }
    function toggle() { if (opened) close(); else open() }
    function run(sub) {
        close()
        if (sub.fn) sub.fn()
        else Quickshell.execDetached(sub.cmd)
    }
    function step(d) { selected = (selected + d + count) % count }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }

    IpcHandler {
        target: "quickmenu"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    PanelWindow {
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:quickmenu"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.opened
            Keys.onEscapePressed: root.close()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) { root.step(1); event.accepted = true }
                else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) { root.step(-1); event.accepted = true }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { root.run(root.items[root.selected].subs[0]); event.accepted = true }
                else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + root.count) { root.selected = event.key - Qt.Key_1; event.accepted = true }
            }

            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: Look.scrim * root.reveal
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.close()
                    onWheel: wheel => root.step(wheel.angleDelta.y < 0 ? 1 : -1)
                }
            }

            Item {
                id: dial
                readonly property real dr: root.discSize / 2
                readonly property real stepDeg: 360 / root.count
                width: root.discSize; height: width
                x: parent.width / 2 - width / 2 - 150
                y: parent.height / 2 - height / 2
                // slides in from the right and fades at the same time
                readonly property real shift: BarSettings.slide ? (1 - root.reveal) * 220 : 0
                scale: BarSettings.slide ? 1 : 0.94 + 0.06 * root.reveal
                opacity: Math.min(1, root.reveal * 1.25)
                transformOrigin: Item.Center
                transform: Translate { x: dial.shift }

                // the disc
                Rectangle {
                    anchors.fill: parent; radius: width / 2
                    color: Look.cardSolid
                }

                // labels around the rim, turned to follow the circle and kept upright
                Repeater {
                    model: root.items
                    delegate: Item {
                        id: rim
                        required property var modelData
                        required property int index
                        readonly property real a: -90 + (index + 0.5) * dial.stepDeg
                        readonly property real rad: a * Math.PI / 180
                        readonly property bool on: root.selected === index
                        x: dial.dr + Math.cos(rad) * (dial.dr - 24)
                        y: dial.dr + Math.sin(rad) * (dial.dr - 24)
                        rotation: a + 90 + (Math.sin(rad) > 0.01 ? 180 : 0)
                        Text {
                            anchors.centerIn: parent
                            text: Look.micro(rim.modelData.label)
                            color: rim.on ? Look.ink : Look.inkFaint
                            font.family: Look.font; font.pixelSize: 11; font.letterSpacing: Look.microSpacing
                            font.weight: rim.on ? Font.DemiBold : Font.Normal
                            Behavior on color { ColorAnimation { duration: Motion.panel(240) } }
                        }
                    }
                }

                // the petal wheel
                RadialMenu {
                    id: wheel
                    anchors.centerIn: parent
                    size: root.discSize - 96
                    model: root.items.map(i => ({ id: i.label, label: i.label, iconName: i.icon }))
                    numbered: true
                    showLabels: false
                    title: "QUICK"
                    subtitle: root.items[root.selected].label
                    reveal: Math.min(1, root.reveal * 1.25)
                    onHovered: i => root.selected = i
                    onActivated: i => root.run(root.items[i].subs[0])
                }
                Binding { target: wheel; property: "selected"; value: root.selected }
            }

            // actions for the highlighted item, wrapped around the rim: every pill's inner end sits
            // `gap` px off the disc. Five fixed slots, so changing petal glides instead of rebuilding.
            Item {
                id: fan
                readonly property real gap: 4
                readonly property real inner: dial.dr + gap
                // angle between neighbours that leaves about 8 px between pills
                readonly property real spread: 56 / (inner + 24) * 180 / Math.PI
                x: dial.x + dial.dr
                y: dial.y + dial.dr
                transform: Translate { x: dial.shift }

                Repeater {
                    model: 5
                    delegate: Item {
                        id: slot
                        required property int index
                        readonly property var sub: root.items[root.selected].subs[index] || null
                        readonly property int n: root.items[root.selected].subs.length
                        // staggered entrance, all five together on the way out
                        readonly property real p: root.opened ? Math.max(0, Math.min(1, root.reveal * 1.5 - 0.15 - index * 0.07)) : root.reveal
                        property string label: ""
                        function refresh() { if (sub) { label = sub.t; labelIn.restart() } }
                        onSubChanged: refresh()
                        Component.onCompleted: refresh()

                        rotation: (Math.min(index, n - 1) - (n - 1) / 2) * fan.spread
                        opacity: (sub ? 1 : 0) * p
                        visible: opacity > 0.01
                        Behavior on rotation { NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                        Rectangle {
                            x: fan.inner + (1 - slot.p) * -24
                            y: -height / 2
                            width: 250; height: 48
                            radius: ma.pressed ? 16 : 24
                            color: ma.containsMouse ? Look.pillOn : Look.card
                            Behavior on color { ColorAnimation { duration: Motion.panel(180) } }
                            Behavior on radius { NumberAnimation { duration: Motion.panel(140) } }
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 22
                                anchors.right: parent.right; anchors.rightMargin: 44; elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                text: slot.label
                                color: ma.containsMouse ? Look.pillOnInk : Look.ink
                                font.family: Appearance.font; font.pixelSize: 14
                                NumberAnimation on opacity { id: labelIn; from: 0; to: 1; duration: Motion.panel(300) }
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰅂"; color: ma.containsMouse ? Look.pillOnInk : Look.inkFaint; font.pixelSize: 14
                            }
                            MouseArea {
                                id: ma
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                enabled: !!slot.sub
                                onClicked: root.run(slot.sub)
                            }
                        }
                    }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 36
                opacity: root.reveal
                text: Look.micro("Hover or scroll to choose  ·  click to run  ·  1-8 jump  ·  Esc closes")
                color: Look.inkFaint
                font.family: Appearance.font; font.pixelSize: 11; font.letterSpacing: Look.microSpacing
            }
        }
    }
}
