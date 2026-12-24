// CornerDock.qml - a surface flowing out of a screen corner, with the same curves as SlideSurface.
import QtQuick
import QtQuick.Shapes
import "../core"

Item {
    id: cd
    property string corner: "tr"
    property real bodyW: 0
    property real bodyH: 0
    readonly property real c: 22                  // shoulder, as SlideSurface
    readonly property real r: Theme.r(28)
    width: bodyW + c
    height: bodyH + c
    Shape {                                       // drawn for top-right, mirrored for the others
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            origin.x: cd.width / 2; origin.y: cd.height / 2
            xScale: cd.corner[1] === "l" ? -1 : 1
            yScale: cd.corner[0] === "b" ? -1 : 1
        }
        ShapePath {
            fillColor: Surface.fill(Theme.cBg)
            strokeWidth: -1
            startX: 0; startY: 0
            PathLine { x: cd.width; y: 0 }
            PathLine { x: cd.width; y: cd.height }
            PathCubic { x: cd.width - cd.c; y: cd.height - cd.c; control1X: cd.width; control1Y: cd.height - cd.c * 0.6; control2X: cd.width - cd.c * 0.4; control2Y: cd.height - cd.c }
            PathLine { x: cd.c + cd.r; y: cd.height - cd.c }
            PathCubic { x: cd.c; y: cd.height - cd.c - cd.r; control1X: cd.c + cd.r * 0.4; control1Y: cd.height - cd.c; control2X: cd.c; control2Y: cd.height - cd.c - cd.r * 0.4 }
            PathLine { x: cd.c; y: cd.c }
            PathCubic { x: 0; y: 0; control1X: cd.c; control1Y: cd.c * 0.4; control2X: cd.c * 0.6; control2Y: 0 }
        }
    }
}
