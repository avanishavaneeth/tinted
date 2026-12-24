// BatteryGlyph.qml - one 24x24 filled vector icon, used by BatteryWidget.
import QtQuick
import QtQuick.Shapes
import "../core"

Item {
    id: g
    property string path: ""
    property color ink: M3.surfaceText
    property real size: 24
    width: size; height: size
    Shape {
        width: 24; height: 24
        preferredRendererType: Shape.CurveRenderer
        transform: Scale { xScale: g.size / 24; yScale: g.size / 24 }
        ShapePath {
            fillColor: g.ink; strokeColor: "transparent"; strokeWidth: -1
            PathSvg { path: g.path }
        }
    }
}
