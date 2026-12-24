// LayoutPreview.qml - a miniature desktop that redraws live from the Hyprland values,
// so border size, gaps and rounding are seen as they change instead of guessed from numbers.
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
    id: pv
    property real gapsIn: 5
    property real gapsOut: 10
    property real rounding: 12
    property real borderSize: 2
    readonly property real k: 0.75               // preview px per real px

    width: parent ? parent.width : 400
    height: 168
    radius: M3.cornerL
    clip: true
    border.width: 1
    border.color: M3.outlineVariant
    gradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: M3.a(M3.primary, 0.20) }
        GradientStop { position: 1.0; color: M3.a(M3.primary, 0.05) }
    }

    // a tiny bar so the margins read as "gap to the screen edge"
    Rectangle {
        id: bar
        x: 10; y: 8
        width: parent.width - 20
        height: 8
        radius: 4
        color: M3.a(M3.surfaceText, 0.12)
    }

    Item {
        id: area
        x: Math.max(4, pv.gapsOut * pv.k)
        y: bar.y + bar.height + Math.max(4, pv.gapsOut * pv.k)
        width: pv.width - x * 2
        height: pv.height - y - Math.max(4, pv.gapsOut * pv.k)
        Behavior on x      { NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on y      { NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        readonly property real g: pv.gapsIn * pv.k
        readonly property real leftW: (width - g) * 0.58

        Rectangle {                                   // focused window: accent border
            id: wA
            x: 0; y: 0
            width: area.leftW
            height: area.height
            radius: Math.min(pv.rounding * pv.k, Math.min(width, height) / 2)
            color: M3.surface
            border.width: pv.borderSize * 0.75
            border.color: M3.primary
            Behavior on width        { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on radius       { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on border.width { NumberAnimation { duration: Motion.ms(140) } }
            Rectangle { x: 10; y: 10; width: parent.width * 0.45; height: 6; radius: 3; color: M3.a(M3.surfaceText, 0.22) }
            Rectangle { x: 10; y: 24; width: parent.width * 0.7;  height: 6; radius: 3; color: M3.a(M3.surfaceText, 0.10) }
            Rectangle { x: 10; y: 38; width: parent.width * 0.55; height: 6; radius: 3; color: M3.a(M3.surfaceText, 0.10) }
        }
        Rectangle {                                   // other windows: quiet border
            x: area.leftW + area.g; y: 0
            width: area.width - x
            height: (area.height - area.g) / 2
            radius: Math.min(pv.rounding * pv.k, Math.min(width, height) / 2)
            color: M3.surface
            border.width: pv.borderSize * 0.75
            border.color: M3.outlineVariant
            Behavior on x            { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on height       { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on radius       { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on border.width { NumberAnimation { duration: Motion.ms(140) } }
        }
        Rectangle {
            x: area.leftW + area.g
            y: (area.height - area.g) / 2 + area.g
            width: area.width - x
            height: (area.height - area.g) / 2
            radius: Math.min(pv.rounding * pv.k, Math.min(width, height) / 2)
            color: M3.surface
            border.width: pv.borderSize * 0.75
            border.color: M3.outlineVariant
            Behavior on x            { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on y            { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on height       { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on radius       { NumberAnimation { duration: Motion.ms(140) } }
            Behavior on border.width { NumberAnimation { duration: Motion.ms(140) } }
        }
    }
}
