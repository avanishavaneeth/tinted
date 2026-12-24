// StopwatchWidget.qml - stopwatch with laps.
//
//   Play / pause   start, stop, resume
//   Lap            record a lap (while running)       Reset   clear (while stopped)
//   Right-click    digital + laps  <->  dial
import Quickshell
import QtQuick
import QtQuick.Shapes
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Item {
    id: w
    property var host: null
    property int variant: 0                  // 0 digital, 1 dial
    signal variantEdited(int v)

    property real acc: 0                     // ms collected before the current run
    property real startAt: 0                 // epoch ms of the current run, 0 when stopped
    property real now: Date.now()
    property var laps: []                    // newest first, each = total elapsed ms

    readonly property bool running: startAt > 0
    readonly property real elapsed: acc + (running ? now - startAt : 0)

    function pad(n, l) { var s = String(n); while (s.length < (l || 2)) s = "0" + s; return s }
    function fmt(ms) {
        var cs = Math.floor(ms / 10) % 100
        var s = Math.floor(ms / 1000) % 60
        var m = Math.floor(ms / 60000) % 60
        var h = Math.floor(ms / 3600000)
        return (h > 0 ? h + ":" + pad(m) : pad(m)) + ":" + pad(s) + "." + pad(cs)
    }

    function toggle() {
        if (running) { acc += Date.now() - startAt; startAt = 0 }
        else { now = Date.now(); startAt = now }
    }
    function lapOrReset() {
        if (running) laps = [elapsed].concat(laps).slice(0, 20)
        else { acc = 0; laps = [] }
    }

    Timer {
        interval: 33; repeat: true; running: w.running
        onTriggered: w.now = Date.now()
    }

    readonly property real pad2: 16
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onPressed: { w.variant = (w.variant + 1) % 2; w.variantEdited(w.variant) }
    }

    // ============================= 0: digital + laps ================================================
    Item {
        visible: w.variant === 0
        anchors { fill: parent; margins: w.pad2; bottomMargin: w.pad2 + 54 }
        Text {
            id: big
            width: parent.width; height: Math.min(parent.height * 0.4, 64)
            text: w.fmt(w.elapsed)
            font.family: NothingStyle.numFont; font.weight: Font.Bold
            font.pixelSize: 200; fontSizeMode: Text.Fit; minimumPixelSize: 10
            horizontalAlignment: Text.AlignLeft; verticalAlignment: Text.AlignVCenter
            color: w.running ? M3.surfaceText : M3.surfaceVariantText
            Behavior on color { ColorAnimation { duration: Motion.widget(200) } }
        }
        Column {
            anchors { left: parent.left; right: parent.right; top: big.bottom; topMargin: 6 }
            spacing: 2
            Repeater {
                model: Math.min(3, w.laps.length)
                Item {
                    required property int index
                    width: parent.width; height: 20
                    Text {
                        text: "Lap " + (w.laps.length - index)
                        font.family: M3.font; font.pixelSize: 12; color: M3.surfaceVariantText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        readonly property real prev: index + 1 < w.laps.length ? w.laps[index + 1] : 0
                        text: w.fmt(w.laps[index] - prev)
                        font.family: NothingStyle.numFont; font.pixelSize: 13; font.weight: Font.Medium
                        color: index === 0 ? M3.primary : M3.surfaceText
                    }
                }
            }
            Text {
                visible: w.laps.length === 0
                text: w.running ? "Tap the flag to record a lap" : "Press play to start"
                font.family: M3.font; font.pixelSize: 12; color: M3.surfaceVariantText
            }
        }
    }

    // ============================= 1: dial =======================================================
    Item {
        id: dial
        visible: w.variant === 1
        readonly property real side: Math.max(60, Math.min(w.width - w.pad2 * 2, w.height - w.pad2 * 2 - 54))
        width: side; height: side
        x: (w.width - width) / 2; y: w.pad2
        Repeater {
            model: w.variant === 1 ? 60 : 0
            Rectangle {
                required property int index
                readonly property real a: index / 60 * Math.PI * 2
                readonly property int cur: Math.floor(w.elapsed / 1000) % 60
                width: dial.width * (index % 5 === 0 ? 0.04 : 0.024); height: width; radius: width / 2
                x: dial.width / 2 + Math.sin(a) * dial.width * 0.44 - width / 2
                y: dial.height / 2 - Math.cos(a) * dial.height * 0.44 - height / 2
                color: w.elapsed > 0 && index <= cur ? M3.primary
                     : NothingStyle.a(M3.surfaceText, index % 5 === 0 ? 0.4 : 0.16)
            }
        }
        // sweeping hand
        Item {
            x: dial.width / 2; y: dial.height / 2; width: 0; height: 0
            rotation: (w.elapsed / 1000 % 60) * 6
            Rectangle {
                width: Math.max(3, dial.width * 0.02); height: dial.width * 0.34
                radius: width / 2; color: M3.primary
                x: -width / 2; y: -height
                antialiasing: true
            }
        }
        Rectangle {
            width: dial.width * 0.06; height: width; radius: width / 2
            x: dial.width / 2 - width / 2; y: dial.height / 2 - height / 2
            color: M3.primary
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.verticalCenter; topMargin: dial.height * 0.1 }
            text: w.fmt(w.elapsed)
            font.family: NothingStyle.numFont; font.weight: Font.Bold
            font.pixelSize: dial.width * 0.13
            color: M3.surfaceText
        }
    }

    Row {
        spacing: 10
        x: (w.width - width) / 2
        y: w.height - w.pad2 - height
        M3Button {
            glyph: w.running ? "\uf024" : "\uf01e"
            onClicked: w.lapOrReset()
        }
        M3Button {
            width: 56; primary: true
            glyph: w.running ? "\uf04c" : "\uf04b"
            onClicked: w.toggle()
        }
    }
}
