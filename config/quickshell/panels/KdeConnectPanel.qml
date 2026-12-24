import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import "../core"
import "../components"

// KDE Connect drawer: qs ipc call kdeconnect toggle
Scope {
    id: root

    property bool opened: false
    property var devices: []
    property string selected: ""
    property string note: ""
    readonly property var current: devices.find(d => d.id === selected) || null
    readonly property string helper: Quickshell.env("HOME") + "/.config/quickshell/scripts/kdeconnectctl.py"

    onOpenedChanged: {
        if (opened) { PanelSwitcher.open("kdeconnect"); note = ""; reload() }
        else PanelSwitcher.close("kdeconnect")
    }
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "kdeconnect" && root.opened) root.opened = false }
    }
    IpcHandler {
        target: "kdeconnect"
        function toggle() { root.opened = !root.opened }
        function open() { root.opened = true }
        function close() { root.opened = false }
    }

    function parse(text) {
        try { return JSON.parse(text) } catch (e) { return { ok: false, error: "KDE Connect did not answer" } }
    }
    function reload() { if (!lister.running) lister.running = true }
    signal played(string cmd)
    function run(cmd, extra) {
        if (actor.running) return
        played(cmd)
        const args = ["python3", helper, cmd]
        if (cmd !== "refresh") args.push(selected)
        if (extra !== undefined) args.push(extra)
        note = "Working\u2026"
        actor.command = args
        actor.running = true
    }

    Process {
        id: lister
        command: ["python3", root.helper, "list"]
        stdout: StdioCollector { id: listOut }
        onExited: {
            const r = root.parse(listOut.text)
            if (!r.ok) { root.note = r.error; return }
            if (JSON.stringify(r.devices) !== JSON.stringify(root.devices)) root.devices = r.devices
            if (!r.devices.some(d => d.id === root.selected))
                root.selected = r.devices.length ? r.devices[0].id : ""
        }
    }
    Process {
        id: actor
        stdout: StdioCollector { id: actOut }
        onExited: {
            const r = root.parse(actOut.text)
            root.note = r.ok ? (r.message || "") : r.error
            root.reload()
        }
    }
    Timer { interval: 4000; repeat: true; running: root.opened; onTriggered: root.reload() }

    component Txt: Text {
        color: Colors.fg
        font.family: Appearance.font
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    // Material-style tonal button
    component Tile: Rectangle {
        id: tile
        property string label
        property string glyph: ""
        signal clicked()
        height: 44
        scale: hover.pressed ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: Motion.widget(320); easing.type: Easing.OutBack; easing.overshoot: 3 } }
        radius: Theme.r(hover.pressed ? 12 : 22)
        color: Qt.alpha(Colors.fg, hover.containsMouse ? 0.14 : 0.07)
        Behavior on radius { NumberAnimation { duration: Motion.widget(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on color { ColorAnimation { duration: Motion.widget(160) } }
        Row {
            anchors.centerIn: parent
            spacing: 8
            Txt {
                id: icon
                visible: tile.glyph !== ""
                text: tile.glyph
                font.pixelSize: 16
                SequentialAnimation {
                    id: wiggle
                    NumberAnimation { target: icon; property: "rotation"; to: -22; duration: Motion.widget(80) }
                    NumberAnimation { target: icon; property: "rotation"; to: 18; duration: Motion.widget(110) }
                    NumberAnimation { target: icon; property: "rotation"; to: 0; duration: Motion.widget(380); easing.type: Easing.OutElastic }
                }
            }
            Txt { text: tile.label }
        }
        onClicked: wiggle.restart()
        MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.clicked() }
    }

    // A small phone that acts out whatever you just asked for
    component Stage: Item {
        id: stage
        property string cmd: ""
        property real k: 0            // 0 -> 1 over one performance
        readonly property bool ringing: cmd === "ring"
        readonly property bool sending: ["clipboard", "file", "send"].indexOf(cmd) >= 0
        readonly property real swing: Math.sin(k * Math.PI * 14) * (1 - k)
        height: 112
        function play(c) { cmd = c; show.restart() }
        NumberAnimation { id: show; target: stage; property: "k"; from: 0; to: 1; duration: Motion.widget(1300) }

        Repeater {                    // sound and ping ripples
            model: 3
            Rectangle {
                required property int index
                readonly property real w: Math.max(0, Math.min(1, stage.k * 1.6 - index * 0.25))
                anchors.centerIn: parent
                width: 60 + w * 150
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: Colors.fg
                opacity: (stage.ringing || stage.cmd === "ping" || stage.cmd === "pair") && w > 0 ? (1 - w) * 0.35 : 0
            }
        }
        Rectangle {
            id: phone
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: stage.cmd === "unpair" || stage.cmd === "reject" ? stage.swing * 14 : 0
            width: 50
            height: 90
            radius: 13
            color: Qt.alpha(Colors.fg, 0.08)
            border.width: 2
            border.color: Colors.fg
            rotation: stage.ringing ? stage.swing * 20 : 0
            scale: 1 + (stage.cmd === "ping" || stage.cmd === "accept" ? Math.sin(stage.k * Math.PI) * 0.15 : 0)
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 7; width: 16; height: 4; radius: 2; color: Colors.fg }
            Txt {
                anchors.centerIn: parent
                font.pixelSize: 22
                text: String.fromCodePoint(stage.ringing ? 0xF009E : stage.cmd === "browse" ? 0xF024B : 0xF011C)
                scale: stage.cmd === "browse" ? 1 + Math.sin(stage.k * Math.PI) * 0.6 : 1
            }
        }
        Txt {                         // parcel flying into the phone
            visible: stage.sending && stage.k > 0 && stage.k < 1
            text: String.fromCodePoint(stage.cmd === "file" ? 0xF0552 : stage.cmd === "clipboard" ? 0xF0147 : 0xF048A)
            font.pixelSize: 24
            readonly property real f: Math.min(1, stage.k * 1.4)
            x: f * (stage.width / 2 - width / 2)
            y: stage.height / 2 - height / 2 - Math.sin(f * Math.PI) * 44
            rotation: (1 - f) * -35
            scale: 1 - f * 0.6
            opacity: 1 - f * f * f
        }
    }

    PanelWindow {
        id: panel
        visible: root.opened || morph.t > 0
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.opened ? bodySlot : null }
        color: "transparent"
        WlrLayershell.namespace: "quickshell:kdeconnect"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Item {
            id: bodySlot
            x: BarSettings.slide ? parent.width - width : (parent.width - width) / 2
            y: (parent.height - height) / 2
            width: 400
            height: column.implicitHeight + 40
            Behavior on height { NumberAnimation { duration: Motion.widget(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "kdeconnect"
            slideFrom: "right"
            shown: root.opened
            originItem: bodySlot
            screenName: panel.screen ? panel.screen.name : ""

            SlideSurface { target: body; edge: "right" }

            Rectangle {
                id: body
                x: bodySlot.x
                y: bodySlot.y
                width: bodySlot.width
                height: bodySlot.height
                radius: Theme.r(28)
                color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
                focus: root.opened
                clip: true
                Keys.onEscapePressed: root.opened = false

                Column {
                    id: column
                    x: 20; y: 20
                    width: parent.width - 40
                    spacing: 10
                    add: Transition {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.widget(300) }
                    }
                    move: Transition {
                        NumberAnimation { properties: "y"; duration: Motion.widget(360); easing.type: Easing.OutBack }
                    }

                    Item {
                        width: parent.width; height: 36
                        Txt { anchors.verticalCenter: parent.verticalCenter; text: "Phone"; font.pixelSize: 20; font.weight: Font.DemiBold }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            Tile { width: 36; height: 36; label: "\u21bb"; onClicked: root.run("refresh") }
                            Tile { width: 36; height: 36; label: "\u00d7"; onClicked: root.opened = false }
                        }
                    }

                    Stage {
                        id: show
                        width: parent.width
                        Connections { target: root; function onPlayed(cmd) { show.play(cmd) } }
                    }

                    Txt {
                        visible: root.devices.length === 0
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Colors.label2
                        text: "No devices yet. Open KDE Connect on your phone, on the same Wi-Fi."
                    }

                    Repeater {
                        model: root.devices
                        Rectangle {
                            id: row
                            required property var modelData
                            width: column.width
                            height: 58
                            radius: Theme.r(18)
                            Behavior on color { ColorAnimation { duration: Motion.widget(220) } }
                            color: modelData.id === root.selected ? Qt.alpha(Colors.fg, 0.12) : "transparent"
                            Txt { x: 16; y: 10; width: parent.width - 110; text: row.modelData.name; font.weight: Font.DemiBold }
                            Txt {
                                x: 16; y: 32
                                color: Colors.label2
                                font.pixelSize: 11
                                text: !row.modelData.reachable ? "Offline" : row.modelData.paired ? "Connected" : "Not paired"
                            }
                            Txt {
                                anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                                visible: row.modelData.reachable && row.modelData.battery >= 0
                                text: row.modelData.battery + "%" + (row.modelData.charging ? " \u26a1" : "")
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.selected = row.modelData.id }
                        }
                    }

                    Grid {
                        visible: root.current !== null && root.current.paired && root.current.reachable
                        width: parent.width
                        columns: 2
                        spacing: 8
                        Repeater {
                            model: [["ring", "Find phone", 0xF009E], ["ping", "Ping", 0xF0003], ["clipboard", "Send clipboard", 0xF0147],
                                    ["file", "Send file", 0xF0552], ["browse", "Browse files", 0xF024B], ["unpair", "Unpair", 0xF0338]]
                            Tile {
                                required property var modelData
                                width: (column.width - 8) / 2
                                label: modelData[1]
                                glyph: String.fromCodePoint(modelData[2])
                                onClicked: root.run(modelData[0])
                            }
                        }
                    }

                    TextField {
                        id: field
                        visible: root.current !== null && root.current.paired && root.current.reachable
                        width: parent.width
                        height: 44
                        leftPadding: 16
                        placeholderText: "Send a link or text, then press Enter"
                        placeholderTextColor: Colors.label2
                        color: Colors.fg
                        font.family: Appearance.font
                        font.pixelSize: 13
                        background: Rectangle { radius: Theme.r(22); color: Qt.alpha(Colors.fg, 0.07) }
                        onAccepted: if (text.trim()) { root.run("send", text.trim()); text = "" }
                        Keys.onEscapePressed: root.opened = false
                    }

                    Row {
                        visible: root.current !== null && !root.current.paired && root.current.reachable
                        spacing: 8
                        Tile { width: (column.width - 8) / 2; label: root.current && root.current.incoming ? "Accept" : "Pair"
                               onClicked: root.run(root.current.incoming ? "accept" : "pair") }
                        Tile { width: (column.width - 8) / 2; label: "Decline"; visible: root.current !== null && root.current.incoming === true
                               onClicked: root.run("reject") }
                    }

                    Txt { visible: root.note !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Colors.label2; text: root.note }
                }
            }
        }
    }
}
