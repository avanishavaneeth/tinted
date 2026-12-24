// SideDock.qml - a surface flowing out of a screen side (the flat sibling of CornerDock).
import QtQuick
import QtQuick.Shapes
import "../core"

Item {
    id: sd
    property string side: "t"                     // t | b | l | r
    readonly property real c: 22                  // shoulder, as CornerDock
    readonly property real r: Theme.r(28)
    readonly property bool flat: side === "t" || side === "b"
    Shape {                                       // drawn for the top side, rotated for the others
        anchors.centerIn: parent
        width: sd.flat ? sd.width : sd.height
        height: sd.flat ? sd.height : sd.width
        rotation: sd.side === "r" ? 90 : sd.side === "b" ? 180 : sd.side === "l" ? -90 : 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: p
            readonly property real w: sd.flat ? sd.width : sd.height
            readonly property real h: sd.flat ? sd.height : sd.width
            fillColor: Surface.fill(Theme.cBg)
            strokeWidth: -1
            startX: 0; startY: 0
            PathCubic { x: sd.c; y: sd.c; control1X: sd.c * 0.6; control1Y: 0; control2X: sd.c; control2Y: sd.c * 0.4 }
            PathLine { x: sd.c; y: p.h - sd.r }
            PathCubic { x: sd.c + sd.r; y: p.h; control1X: sd.c; control1Y: p.h - sd.r * 0.4; control2X: sd.c + sd.r * 0.4; control2Y: p.h }
            PathLine { x: p.w - sd.c - sd.r; y: p.h }
            PathCubic { x: p.w - sd.c; y: p.h - sd.r; control1X: p.w - sd.c - sd.r * 0.4; control1Y: p.h; control2X: p.w - sd.c; control2Y: p.h - sd.r * 0.4 }
            PathLine { x: p.w - sd.c; y: sd.c }
            PathCubic { x: p.w; y: 0; control1X: p.w - sd.c; control1Y: sd.c * 0.4; control2X: p.w - sd.c * 0.6; control2Y: 0 }
        }
    }
}
