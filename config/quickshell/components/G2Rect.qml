// G2Rect - drop-in replacement for Rectangle with G2 (curvature-continuous) corners.
//
// A normal Rectangle rounds its corners with a circular arc. The curvature jumps
// from 0 (straight edge) to 1/r (arc) at the join, which is only G1 continuous and
// reads as a faint "edge" where the corner begins. G2Rect instead eases the curvature
// in and out with cubic Beziers (the same construction as Apple's continuous corners),
// so the transition is smooth. With smoothing = 1 there is no circular arc left at all.
//
// Supports the Rectangle properties this config uses:
//   color, radius, border.width, border.color, gradient, clip, layer.*, anchors, ...
// Extra property:
//   smoothing  0 = ordinary circular corner, 1 = full G2 corner (default)
// Pills and circles (radius >= half the shortest side) have no room for the easing,
// so they stay ordinary semicircular ends.
import QtQuick
import QtQuick.Shapes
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

    property color color: "white"
    property real radius: 0
    property real smoothing: 0.0
    property Gradient gradient: null
    property alias border: borderGroup

    G2Border {
        id: borderGroup
    }

    // ---- geometry -------------------------------------------------------
    function _num(v) { return Math.round(v * 1000) / 1000 }

    // SVG path of a rounded rect with G2 corners.
    function squircle(x, y, w, h, r, s) {
        w = Math.max(0, w); h = Math.max(0, h)
        var budget = Math.min(w, h) / 2
        r = Math.min(Math.max(0, r), budget)
        if (r < 0.01 || budget < 0.01)
            return "M" + x + " " + y + " h" + w + " v" + h + " h" + (-w) + " Z"

        var sm = Math.min(Math.max(0, s), budget / r - 1)
        var p = Math.min((1 + s) * r, budget)
        var arcMeasure = 90 * (1 - sm)
        var rad = Math.PI / 180
        var L = Math.sin(arcMeasure / 2 * rad) * r * Math.SQRT2
        var alpha = (90 - arcMeasure) / 2
        var p34 = r * Math.tan(alpha / 2 * rad)
        var beta = 45 * sm
        var c = p34 * Math.cos(beta * rad)
        var d = c * Math.tan(beta * rad)
        var b = (p - L - c - d) / 3
        var a = 2 * b
        var ab = a + b, abc = a + b + c, bc = b + c
        var arc = L > 0.001

        function n(v) { return _num(v) }
        function corner(c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, ax, ay) {
            return " c" + n(c1) + " " + n(c2) + " " + n(c3) + " " + n(c4) + " " + n(c5) + " " + n(c6)
                + (arc ? " a" + n(r) + " " + n(r) + " 0 0 1 " + n(ax) + " " + n(ay) : "")
                + " c" + n(c7) + " " + n(c8) + " " + n(c9) + " " + n(c10) + " " + n(c11) + " " + n(c12)
        }

        var out = "M" + n(x + w - p) + " " + n(y)
        // top right
        out += corner(a, 0, ab, 0, abc, d,   d, c, d, bc, d, abc,   L, L)
        out += " L" + n(x + w) + " " + n(y + h - p)
        // bottom right
        out += corner(0, a, 0, ab, -d, abc,   -c, d, -bc, d, -abc, d,   -L, L)
        out += " L" + n(x + p) + " " + n(y + h)
        // bottom left
        out += corner(-a, 0, -ab, 0, -abc, -d,   -d, -c, -d, -bc, -d, -abc,   -L, -L)
        out += " L" + n(x) + " " + n(y + p)
        // top left
        out += corner(0, -a, 0, -ab, d, -abc,   c, -d, bc, -d, abc, -d,   L, -L)
        return out + " Z"
    }

    // Gradient helpers (a Rectangle gradient may have any number of stops; we mirror up to 4).
    function gpos(i) {
        var s = gradient ? gradient.stops : null
        if (!s || s.length === 0) return 1
        return s[Math.min(i, s.length - 1)].position
    }
    function gcol(i) {
        var s = gradient ? gradient.stops : null
        if (!s || s.length === 0) return "transparent"
        return s[Math.min(i, s.length - 1)].color
    }

    readonly property real _bw: Math.max(0, border.width)
    readonly property string _fillPath: squircle(0, 0, width, height, radius, smoothing)
    readonly property string _strokePath: squircle(_bw / 2, _bw / 2, width - _bw, height - _bw,
                                                   radius - _bw / 2, smoothing)

    // solid fill + border
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: root.width > 0 && root.height > 0

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: root.gradient ? "transparent" : root.color
            PathSvg { path: root._fillPath }
        }
        ShapePath {
            strokeWidth: root._bw > 0 ? root._bw : -1
            strokeColor: root._bw > 0 ? root.border.color : "transparent"
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root._bw > 0 ? root._strokePath : "" }
        }
    }

    // gradient fill (only built when a gradient is set)
    Loader {
        anchors.fill: parent
        active: root.gradient !== null
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0; y1: 0
                    x2: root.gradient && root.gradient.orientation === Gradient.Horizontal ? root.width : 0
                    y2: root.gradient && root.gradient.orientation === Gradient.Horizontal ? 0 : root.height
                    GradientStop { position: root.gpos(0); color: root.gcol(0) }
                    GradientStop { position: root.gpos(1); color: root.gcol(1) }
                    GradientStop { position: root.gpos(2); color: root.gcol(2) }
                    GradientStop { position: root.gpos(3); color: root.gcol(3) }
                }
                PathSvg { path: root._fillPath }
            }
        }
    }
}
