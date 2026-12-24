// SettingsChip.qml - soft rounded button / segmented choice.
// More rounded and lively than a sharp rectangle, but not a full stadium pill.
//   SettingsChip { label: "Top"; selected: pos === "top"; onClicked: ... }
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
    id: c
    property string label: ""
    property bool selected: false
    property bool danger: false
    property real padX: 13
    signal clicked()

    implicitWidth: txt.implicitWidth + padX * 2
    implicitHeight: 30
    width: implicitWidth
    height: implicitHeight
    // Precise modern radius — clean and sharp
    radius: Theme.r(10)
    color: selected ? M3.primary
         : (ma.containsMouse ? M3.primaryContainer : M3.surfaceContainerHigh)
    scale: ma.pressed ? 0.95 : (ma.containsMouse ? 1.02 : 1.0)
    opacity: enabled ? 1 : 0.4

    Behavior on color { ColorAnimation { duration: Motion.ms(120) } }
    Behavior on scale {
        NumberAnimation {
            duration: Motion.ms(160)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.spring
        }
    }

    Text {
        id: txt
        anchors.centerIn: parent
        text: c.label
        font.family: M3.font
        font.pixelSize: 13
        font.weight: Font.Medium
        color: c.selected ? M3.primaryText : (c.danger ? M3.error : M3.surfaceText)
        Behavior on color { ColorAnimation { duration: Motion.ms(100) } }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: c.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: c.clicked()
    }
}
