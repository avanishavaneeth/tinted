// DockShape.qml - a surface that grows out of a screen edge: concave shoulders flow from the
// edge into rounded corners (the S curve). Place it over the body; it adds the shoulders itself.
import QtQuick
import QtQuick.Shapes

Item {
    id: d
    property string edge: "top"        // top | bottom | left | right
    property real bodyWidth: 100
    property real bodyHeight: 32
    property real shoulder: 10
    property real radius: 14
    property color color: "black"

    readonly property bool side: edge === "left" || edge === "right"
    width: bodyWidth + (side ? 0 : shoulder * 2)
    height: bodyHeight + (side ? shoulder * 2 : 0)

    Shape {
        id: s
        // always drawn docked to the top, then turned to the wanted edge
        readonly property real w: d.side ? d.height : d.width
        readonly property real h: d.side ? d.width : d.height
        readonly property real c: d.shoulder
        readonly property real r: Math.max(0, Math.min(d.radius, h - c, w / 2 - c))
        width: w
        height: h
        anchors.centerIn: parent
        rotation: d.edge === "bottom" ? 180 : d.edge === "left" ? -90 : d.edge === "right" ? 90 : 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: d.color
            strokeWidth: -1
            startX: 0; startY: 0
            PathCubic { x: s.c; y: s.c; control1X: s.c * 0.6; control1Y: 0; control2X: s.c; control2Y: s.c * 0.4 }
            PathLine { x: s.c; y: s.h - s.r }
            PathCubic { x: s.c + s.r; y: s.h; control1X: s.c; control1Y: s.h - s.r * 0.4; control2X: s.c + s.r * 0.4; control2Y: s.h }
            PathLine { x: s.w - s.c - s.r; y: s.h }
            PathCubic { x: s.w - s.c; y: s.h - s.r; control1X: s.w - s.c - s.r * 0.4; control1Y: s.h; control2X: s.w - s.c; control2Y: s.h - s.r * 0.4 }
            PathLine { x: s.w - s.c; y: s.c }
            PathCubic { x: s.w; y: 0; control1X: s.w - s.c; control1Y: s.c * 0.4; control2X: s.w - s.c * 0.6; control2Y: 0 }
            PathLine { x: 0; y: 0 }
        }
    }
}
