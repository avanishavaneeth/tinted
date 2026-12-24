// PhotoWidget.qml - a picture cut into a shape.
//
//   Tap          next shape (19 Material-style shapes: arch, gem, sunny, cookies, clover, puffy ...)
//   Scroll       next / previous shape
//   Right-click  choose another picture
//   Empty        tap the shape to pick a picture
//   Hover        the picture swells a touch and the card leans toward you
// The card is "bare": only the shape is drawn, so it floats on the desktop.
// Pictures you choose are copied into <shell>/pictures so they stay put.
import Quickshell
import QtQuick
import QtQuick.Shapes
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
    id: w
    property var host: null
    property int variant: 0
    property string src: ""
    signal variantEdited(int v)
    signal pickRequested()

    readonly property real side: Math.min(width, height)

    // ---- the shapes: modelled on Material 3 Expressive, drawn in a 100 x 100 box ---------------
    // Every shape is a list of points, scaled to fill the box and turned into an SVG path.
    function fit(p) {
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        p.forEach(function (q) {
            x0 = Math.min(x0, q[0]); x1 = Math.max(x1, q[0])
            y0 = Math.min(y0, q[1]); y1 = Math.max(y1, q[1])
        })
        var k = 100 / Math.max(x1 - x0, y1 - y0)
        return "M" + p.map(function (q) {
            return (50 + (q[0] - (x0 + x1) / 2) * k).toFixed(2) + " "
                 + (50 + (q[1] - (y0 + y1) / 2) * k).toFixed(2)
        }).join(" L") + " Z"
    }
    // polygon [[x, y, cornerRadius], ...] with circular rounded corners
    function soft(v) {
        var n = v.length, out = []
        for (var i = 0; i < n; i++) {
            var a = v[(i + n - 1) % n], p = v[i], b = v[(i + 1) % n]
            var l1 = Math.hypot(a[0] - p[0], a[1] - p[1]), l2 = Math.hypot(b[0] - p[0], b[1] - p[1])
            var ux = (a[0] - p[0]) / l1, uy = (a[1] - p[1]) / l1
            var vx = (b[0] - p[0]) / l2, vy = (b[1] - p[1]) / l2
            var turn = Math.PI - Math.acos(Math.max(-1, Math.min(1, ux * vx + uy * vy)))
            var half = Math.tan(turn / 2)
            var t = Math.min(p[2] * half, l1 / 2, l2 / 2)
            var k = half > 1e-4 ? 4 / 3 * Math.tan(turn / 4) / half : 2 / 3
            var sx = p[0] + ux * t, sy = p[1] + uy * t, ex = p[0] + vx * t, ey = p[1] + vy * t
            var c1x = sx - ux * t * k, c1y = sy - uy * t * k, c2x = ex - vx * t * k, c2y = ey - vy * t * k
            for (var j = 0; j <= 24; j++) {
                var s = j / 24, m = 1 - s
                out.push([m*m*m*sx + 3*m*m*s*c1x + 3*m*s*s*c2x + s*s*s*ex,
                          m*m*m*sy + 3*m*m*s*c1y + 3*m*s*s*c2y + s*s*s*ey])
            }
        }
        return out
    }
    // n-sided star / cookie: outer radius 50, inner radius, corner radii
    function star(n, inner, ro, ri, rot) {
        var v = []
        for (var i = 0; i < n * 2; i++) {
            var t = (rot || 0) + i * Math.PI / n, r = i % 2 ? inner : 50
            v.push([r * Math.sin(t), -r * Math.cos(t), i % 2 ? ri : ro])
        }
        return fit(soft(v))
    }
    // regular polygon
    function poly(n, corner, rot) {
        var v = []
        for (var i = 0; i < n; i++) {
            var t = (rot || 0) + i * Math.PI * 2 / n
            v.push([50 * Math.sin(t), -50 * Math.cos(t), corner])
        }
        return fit(soft(v))
    }
    // ellipse a x b, turned by tilt radians
    function ell(a, b, tilt) {
        var p = []
        for (var i = 0; i < 240; i++) {
            var t = i / 240 * Math.PI * 2, x = a * Math.cos(t), y = b * Math.sin(t)
            p.push([x * Math.cos(tilt) - y * Math.sin(tilt), x * Math.sin(tilt) + y * Math.cos(tilt)])
        }
        return fit(p)
    }
    // outline of overlapping circles [[x, y, r], ...], seen from the centre
    function puff(c) {
        var p = []
        for (var i = 0; i < 360; i++) {
            var t = i / 360 * Math.PI * 2, dx = Math.cos(t), dy = Math.sin(t), far = 0
            for (var j = 0; j < c.length; j++) {
                var along = dx * c[j][0] + dy * c[j][1]
                var disc = along * along - (c[j][0] * c[j][0] + c[j][1] * c[j][1] - c[j][2] * c[j][2])
                if (disc >= 0) far = Math.max(far, along + Math.sqrt(disc))
            }
            p.push([dx * far, dy * far])
        }
        return fit(p)
    }
    readonly property var shapes: [
        { name: "Circle",     path: ell(50, 50, 0) },
        { name: "Square",     path: fit(soft([[0, 0, 30], [100, 0, 30], [100, 100, 30], [0, 100, 30]])) },
        { name: "Slanted",    path: fit(soft([[18, 0, 24], [108, 0, 24], [90, 100, 24], [-8, 100, 24]])) },
        { name: "Arch",       path: fit(soft([[0, 0, 50], [100, 0, 50], [100, 100, 16], [0, 100, 16]])) },
        { name: "Oval",       path: ell(50, 37, -Math.PI / 4) },
        { name: "Pill",       path: fit(soft([[0, 0, 33], [66, 0, 33], [66, 100, 33], [0, 100, 33]]).map(function (q) {
                                  return [(q[0] - q[1]) * 0.7071, (q[0] + q[1]) * 0.7071] })) },
        { name: "Pentagon",   path: poly(5, 17) },
        { name: "Gem",        path: fit(soft([[50, 0, 14], [96, 28, 14], [82, 96, 14], [18, 96, 14], [4, 28, 14]])) },
        { name: "Sunny",      path: star(8, 40, 8, 8) },
        { name: "Very sunny", path: star(8, 33, 6, 6) },
        { name: "Cookie 4",   path: star(4, 29, 22, 18, Math.PI / 4) },
        { name: "Cookie 6",   path: star(6, 38, 14, 10) },
        { name: "Cookie 7",   path: star(7, 39, 12, 9) },
        { name: "Cookie 9",   path: star(9, 41, 9, 7) },
        { name: "Cookie 12",  path: star(12, 43, 7, 5) },
        { name: "Clover 4",   path: puff([[-22, -22, 28], [22, -22, 28], [22, 22, 28], [-22, 22, 28]]) },
        { name: "Soft burst", path: star(10, 39, 5, 5) },
        { name: "Puffy",      path: puff([[0, 0, 36], [-30, 0, 22], [30, 0, 22], [-17, -15, 21], [17, -15, 21],
                                          [-17, 15, 21], [17, 15, 21]]) },
        { name: "Ghostish",   path: fit(soft([[0, 0, 50], [100, 0, 50], [100, 106, 14], [75, 90, 14],
                                              [50, 106, 14], [25, 90, 14], [0, 106, 14]])) }
    ]
    readonly property string shapePath: shapes[((variant % shapes.length) + shapes.length) % shapes.length].path

    // a filled shape, in a 100 x 100 box
    component ShapeFill: Item {
        id: sf
        property string path
        property color fill: "white"
        width: 100; height: 100
        Shape {
            anchors.fill: parent
            ShapePath {
                fillColor: sf.fill
                strokeColor: "transparent"
                PathSvg { path: sf.path }
            }
        }
    }

    // ---- pop animation on shape change ------------------------------------------------------
    property real pop: 1
    property int dir: 1
    function step(d) { if (swap.running) return; dir = d; swap.start() }
    SequentialAnimation {
        id: swap
        ParallelAnimation {
            NumberAnimation { target: w; property: "pop"; to: 0.78; duration: Motion.widget(110)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
        }
        ScriptAction { script: { w.variant = (w.variant + w.dir + w.shapes.length) % w.shapes.length; w.variantEdited(w.variant) } }
        ParallelAnimation {
            NumberAnimation { target: w; property: "pop"; to: 1; duration: Motion.widget(560)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }
    }

    // ---- the picture, masked by the shape -----------------------------------------------------
    Item {
        id: frame
        anchors.centerIn: parent
        width: w.side; height: w.side
        scale: w.pop * (area.pressed ? 0.97 : (area.containsMouse ? 1.03 : 1))
        Behavior on scale { enabled: !swap.running; NumberAnimation { duration: Motion.widget(300)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }

        // placeholder: just the shape with a plus
        ShapeFill {
            id: ph
            visible: w.src === ""
            fill: M3.primaryContainer
            path: w.shapePath
            scale: frame.width / 100
            transformOrigin: Item.TopLeft
            layer.enabled: true
            layer.samples: 4
        }
        Item {
            visible: w.src === ""
            anchors.centerIn: parent
            width: frame.width * 0.2; height: width
            Rectangle { anchors.centerIn: parent; width: parent.width; height: 3; radius: Theme.r(1.5); color: NothingStyle.red }
            Rectangle { anchors.centerIn: parent; width: 3; height: parent.width; radius: Theme.r(1.5); color: NothingStyle.red }
            scale: area.containsMouse ? 1.3 : 1
            Behavior on scale { NumberAnimation { duration: Motion.widget(300)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        }

        Image {
            id: img
            visible: false
            anchors.fill: parent
            source: w.src !== "" ? "file://" + w.src : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Math.max(64, Math.round(w.side * 2))
            sourceSize.height: Math.max(64, Math.round(w.side * 2))
        }
        // the mask: the shape, alpha only
        Item {
            id: maskItem
            visible: false
            anchors.fill: parent
            layer.enabled: true
            layer.samples: 4
            ShapeFill {
                path: w.shapePath
                scale: maskItem.width / 100
                transformOrigin: Item.TopLeft
            }
        }
        MultiEffect {
            anchors.fill: parent
            visible: w.src !== "" && img.status === Image.Ready
            source: img
            maskEnabled: true
            maskSource: maskItem
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
            autoPaddingEnabled: false
            opacity: visible ? 1 : 0
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onPressed: m => {
            if (m.button === Qt.RightButton || w.src === "") w.pickRequested()
            else w.step(1)
        }
        onWheel: wh => w.step(wh.angleDelta.y > 0 ? -1 : 1)
    }
}
