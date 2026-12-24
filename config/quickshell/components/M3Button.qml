// M3Button.qml - a Material 3 pill / round button for the desktop widgets.
//   M3Button { glyph: "\uf04b"; primary: true; onClicked: ... }
//   M3Button { label: "+1:00"; width: 64 }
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
    property real fontSize: 15
    signal clicked()

    implicitWidth: 44
    implicitHeight: 44
    width: implicitWidth
    height: implicitHeight
    radius: ma.pressed ? Theme.r(14) : Theme.circle(height)
    color: primary ? (ma.containsMouse ? Qt.lighter(M3.primary, 1.1) : M3.primary)
                   : (ma.containsMouse ? M3.primaryContainer : M3.surfaceContainerHigh)
    scale: ma.pressed ? 0.92 : (ma.containsMouse ? 1.08 : 1)
    Behavior on scale { NumberAnimation { duration: Motion.ms(260)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
    Behavior on radius { NumberAnimation { duration: Motion.ms(200)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
    Behavior on color { ColorAnimation { duration: Motion.ms(140) } }

    Text {
        anchors.centerIn: parent
        text: b.label !== "" ? b.label : b.glyph
        font.family: M3.font; font.pixelSize: b.fontSize
        font.weight: b.label !== "" ? Font.Medium : Font.Normal
        color: b.primary ? M3.primaryText : M3.surfaceText
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
