// YearWidget.qml - the year as a grid of dots.
//
//   Hover        dots swell toward the pointer
import Quickshell
import QtQuick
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
    property int variant: 0                  // unused, kept so the host can still set it
    signal variantEdited(int v)

    SystemClock { id: clk; precision: SystemClock.Minutes }
    readonly property date d: clk.date

    readonly property int year: d.getFullYear()
    readonly property int total: (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0 ? 366 : 365
    readonly property int today: Math.round((new Date(year, d.getMonth(), d.getDate()) - new Date(year, 0, 1)) / 86400000) + 1
    readonly property int daysLeft: total - today
    readonly property int pct: Math.floor(today / total * 100)

    property real mx: -1000
    property real my: -1000
    property bool hot: false
    property real hotv: hot ? 1 : 0
    Behavior on hotv { NumberAnimation { duration: Motion.widget(220) } }

    readonly property real pad: 18
    readonly property real gw: width - pad * 2
    readonly property real gh: height - pad * 2 - 38
    readonly property int cols: Math.max(1, Math.ceil(Math.sqrt(total * gw / Math.max(1, gh))))
    readonly property int rows: Math.ceil(total / cols)
    readonly property real pitch: Math.min(gw / cols, gh / rows)

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton          // hover only, nothing to tap
        onPositionChanged: m => { w.mx = m.x; w.my = m.y }
        onEntered: w.hot = true
        onExited: { w.hot = false; w.mx = -1000; w.my = -1000 }
    }

    Item {
        id: grid
        x: w.pad + (w.gw - w.pitch * w.cols) / 2
        y: w.pad
        width: w.pitch * w.cols; height: w.pitch * w.rows
        Repeater {
            model: w.total
            Rectangle {
                required property int index
                readonly property int col: index % w.cols
                readonly property int row: Math.floor(index / w.cols)
                readonly property real cx: grid.x + (col + 0.5) * w.pitch
                readonly property real cy: grid.y + (row + 0.5) * w.pitch
                readonly property real dd: Math.sqrt((cx - w.mx) * (cx - w.mx) + (cy - w.my) * (cy - w.my)) / w.pitch
                readonly property bool isToday: index + 1 === w.today
                readonly property bool past: index + 1 < w.today
                width: w.pitch * 0.62; height: width; radius: width / 2
                x: (col + 0.5) * w.pitch - width / 2
                y: (row + 0.5) * w.pitch - height / 2
                scale: (isToday ? 1.35 : 1) * (1 + 1.1 * w.hotv * Math.exp(-dd * dd / 5))
                z: scale > 1.4 ? 1 : 0
                color: isToday ? NothingStyle.red
                     : past ? NothingStyle.a(NothingStyle.white, 0.85)
                     : NothingStyle.a(NothingStyle.white, 0.13)
            }
        }
    }

    Row {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                  leftMargin: w.pad; rightMargin: w.pad; bottomMargin: w.pad - 2 }
        height: 28
        Text {
            id: pc
            text: w.pct + "%"
            font.family: NothingStyle.numFont; font.weight: Font.Black; font.pixelSize: 24
            color: M3.surfaceText
            anchors.verticalCenter: parent.verticalCenter
        }
        Item { width: parent.width - pc.width - lbl.width; height: 1 }
        Text {
            id: lbl
            anchors.verticalCenter: parent.verticalCenter
            text: w.year + "  ·  " + w.daysLeft + (w.daysLeft === 1 ? " day left" : " days left")
            font.family: M3.font; font.pixelSize: 12
            color: M3.surfaceVariantText
        }
    }
}
