// G2ClipRect - replacement for Quickshell's ClippingRectangle with G2 corners.
// Children are clipped to the same curvature-continuous shape that G2Rect draws.
// Supports: color, radius, smoothing, border.width, border.color, contentUnderBorder.
import QtQuick
import QtQuick.Effects
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Item {
    id: root

    property color color: "transparent"
    property real radius: 0
    property real smoothing: 0.0
    property bool contentUnderBorder: false
    property alias border: borderGroup
    default property alias data: content.data

    G2Border {
        id: borderGroup
    }

    G2Rect {
        anchors.fill: parent
        color: root.color
        radius: root.radius
        smoothing: root.smoothing
    }

    // Border drawn below the content when the content is meant to stay inside it.
    G2Rect {
        anchors.fill: parent
        visible: !root.contentUnderBorder
        color: "transparent"
        radius: root.radius
        smoothing: root.smoothing
        border.width: root.border.width
        border.color: root.border.color
    }

    Item {
        id: content
        anchors.fill: parent
        anchors.margins: root.contentUnderBorder ? 0 : root.border.width
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: clipMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    G2Rect {
        id: clipMask
        anchors.fill: parent
        radius: root.radius
        smoothing: root.smoothing
        visible: false
        layer.enabled: true
    }

    // Border on top of the content.
    G2Rect {
        anchors.fill: parent
        visible: root.contentUnderBorder
        color: "transparent"
        radius: root.radius
        smoothing: root.smoothing
        border.width: root.border.width
        border.color: root.border.color
    }
}
