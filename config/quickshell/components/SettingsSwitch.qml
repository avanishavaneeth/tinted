// SettingsSwitch.qml - Apple-style on/off pill with smoother, more responsive motion.
//   SettingsSwitch { checked: x; onToggled: v => doSomething(v) }
// It does not flip itself: the owner sets `checked` (so a refused change snaps back).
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
    id: s
    property bool checked: false
    signal toggled(bool value)

    implicitWidth: 46
    implicitHeight: 28
    width: implicitWidth
    height: implicitHeight
    radius: height / 2
    color: checked ? M3.primary : M3.surfaceContainerHigh
    border.width: Preferences.bw(checked ? 0 : 1)
    border.color: M3.outlineVariant
    opacity: enabled ? 1 : 0.4
    scale: ma.pressed ? 0.96 : 1.0

    Behavior on color { ColorAnimation { duration: Motion.ms(140) } }
    Behavior on scale {
        NumberAnimation {
            duration: Motion.ms(120)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.spring
        }
    }

    Rectangle {
        id: thumb
        width: ma.pressed ? 26 : 22
        height: 22
        radius: 11
        y: 3
        x: s.checked ? s.width - width - 3 : 3
        color: s.checked ? M3.primaryText : M3.surfaceVariantText
        border.width: Preferences.bw(s.checked ? 0 : 1)
        border.color: Qt.rgba(0, 0, 0, 0.08)

        Behavior on x {
            NumberAnimation {
                duration: Motion.ms(240)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.spring
            }
        }
        Behavior on width { NumberAnimation { duration: Motion.ms(110) } }
        Behavior on color { ColorAnimation { duration: Motion.ms(140) } }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: s.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: s.toggled(!s.checked)
    }
}
