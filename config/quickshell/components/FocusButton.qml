// FocusButton.qml - the round / pill button used across the Focus hub.
//   FocusButton { glyph: "󰐊"; primary: true; size: 64; onClicked: ... }   round, accent
//   FocusButton { label: "Open Obsidian"; glyph: "󰈙" }                    pill with text
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Rectangle {
    id: b
    property string glyph: ""
    property string label: ""
    property bool primary: false
    property bool selected: false          // light pill with dark text (the "THU" chip)
    property real size: 44
    property real fontSize: 16
    signal clicked()

    readonly property bool round: label === ""
    implicitHeight: size
    implicitWidth: round ? size : row.implicitWidth + 34
    width: implicitWidth
    height: implicitHeight
    radius: ma.pressed ? Theme.r(14) : height / 2
    color: primary ? Look.accent
         : selected ? Look.pillOn
         : (ma.containsMouse ? Look.tonalHot : Look.tonal)
    scale: ma.pressed ? 0.94 : (ma.containsMouse ? 1.04 : 1)
    opacity: enabled ? 1 : 0.4
    Behavior on scale { NumberAnimation { duration: Motion.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
    Behavior on radius { NumberAnimation { duration: Motion.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
    Behavior on color { ColorAnimation { duration: Motion.ms(140) } }

    readonly property color ink: (primary || selected) ? Look.pillOnInk : Look.ink

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8
        Text {
            visible: b.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            id: gl
            text: b.glyph
            color: b.ink
            onTextChanged: pop.restart()
            ParallelAnimation {
                id: pop
                NumberAnimation { target: gl; property: "scale"; from: 0.5; to: 1; duration: Motion.ms(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                NumberAnimation { target: gl; property: "opacity"; from: 0; to: 1; duration: Motion.ms(160) }
            }
            font.family: Appearance.font
            font.pixelSize: b.fontSize
        }
        Text {
            visible: b.label !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: b.label
            color: b.ink
            font.family: Appearance.font
            font.pixelSize: 13
            font.weight: Font.Medium
        }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
