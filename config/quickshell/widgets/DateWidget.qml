// DateWidget.qml - today, three clean looks.
//
//   Tap          next look: 0 Tonal  1 Calendar page  2 Dot digits
//   Hover        the dot digits swell toward the pointer
import Quickshell
import Quickshell.Widgets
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
    property int variant: 0
    signal variantEdited(int v)
    readonly property int look: ((variant % 3) + 3) % 3

    SystemClock { id: clk; precision: SystemClock.Minutes }
    readonly property date d: clk.date

    property real mx: -1000
    property real my: -1000
    property bool hot: false
    property real hotv: hot ? 1 : 0
    Behavior on hotv { NumberAnimation { duration: Motion.widget(220) } }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: m => { w.mx = m.x; w.my = m.y }
        onEntered: w.hot = true
        onExited: { w.hot = false; w.mx = -1000; w.my = -1000 }
        onPressed: { w.variant = (w.look + 1) % 3; w.variantEdited(w.variant) }
    }

    // ---- 0: tonal -------------------------------------------------------------------------------
    Item {
        visible: w.look === 0
        anchors { fill: parent; margins: 20 }
        Text {
            id: wd
            text: Qt.formatDateTime(w.d, "dddd")
            font.family: M3.font; font.pixelSize: Math.max(13, w.height * 0.075); font.weight: Font.Medium
            color: M3.primary
        }
        Text {
            id: num
            anchors { left: parent.left; right: parent.right; top: wd.bottom; bottom: foot.top }
            text: Qt.formatDateTime(w.d, "d")
            font.family: NothingStyle.numFont; font.weight: Font.Black
            font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
            horizontalAlignment: Text.AlignLeft; verticalAlignment: Text.AlignVCenter
            color: M3.surfaceText
        }
        Text {
            id: foot
            anchors { left: parent.left; bottom: parent.bottom }
            text: Qt.formatDateTime(w.d, "MMMM yyyy")
            font.family: M3.font; font.pixelSize: Math.max(12, w.height * 0.07)
            color: M3.surfaceVariantText
        }
    }

    // ---- 1: calendar page -------------------------------------------------------------------------
    ClippingRectangle {
        visible: w.look === 1
        anchors { fill: parent; margins: 14 }
        radius: Theme.r(20)
        color: M3.surfaceContainerHigh
        Rectangle {
            id: band
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: parent.height * 0.3
            color: M3.primary
            Text {
                anchors.centerIn: parent
                text: Qt.formatDateTime(w.d, "MMMM").toUpperCase()
                font.family: M3.font; font.weight: Font.Bold; font.letterSpacing: 2
                font.pixelSize: Math.max(11, parent.height * 0.34)
                color: M3.primaryText
            }
        }
        Text {
            anchors { left: parent.left; right: parent.right; top: band.bottom; bottom: dow.top }
            text: Qt.formatDateTime(w.d, "d")
            font.family: NothingStyle.numFont; font.weight: Font.Black
            font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            color: M3.surfaceText
        }
        Text {
            id: dow
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: parent.height * 0.07 }
            text: Qt.formatDateTime(w.d, "dddd")
            font.family: M3.font; font.pixelSize: Math.max(11, parent.height * 0.085); font.weight: Font.Medium
            color: M3.surfaceVariantText
        }
    }

    // ---- 2: dot digits ----------------------------------------------------------------------------
    Item {
        id: dotLook
        visible: w.look === 2
        anchors.fill: parent

        readonly property real sidePad: Math.max(12, w.width * 0.08)
        readonly property real labelSize: Math.max(10, Math.min(dots.pitch * 2, w.height * 0.075))

        // weekday: centred in the space above the digits
        Text {
            id: dwd
            width: parent.width - dotLook.sidePad * 2
            x: dotLook.sidePad
            y: Math.max(dotLook.sidePad * 0.5, (dots.y - height) / 2)
            text: Qt.formatDateTime(w.d, "dddd").toUpperCase()
            font.family: NothingStyle.font
            font.letterSpacing: 1.5
            font.pixelSize: dotLook.labelSize
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 8
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideNone
            color: NothingStyle.red
        }

        DotDigits {
            id: dots
            anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter }
            text: Qt.formatDateTime(w.d, "d")
            pitch: Math.max(2, Math.min(w.width * 0.5 / (text.length === 1 ? 5 : 11), w.height * 0.36 / 7))
            hot: w.hotv
            px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
        }

        // month + year: centred in the space below the digits, never touching the edges
        Text {
            id: dmo
            width: parent.width - dotLook.sidePad * 2
            x: dotLook.sidePad
            y: Math.min(parent.height - height - dotLook.sidePad * 0.5,
                        dots.y + dots.height + (parent.height - dots.y - dots.height - height) / 2)
            text: Qt.formatDateTime(w.d, "MMMM yyyy").toUpperCase()
            font.family: NothingStyle.font
            font.letterSpacing: 1
            font.pixelSize: dotLook.labelSize
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 8
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideNone
            color: NothingStyle.dim
        }
    }
}
