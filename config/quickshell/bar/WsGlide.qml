// WsGlide.qml - the focused-workspace highlight. It lives inside the workspace ListView (under
// the delegates) and travels from one slot to the next, with its own motion for every style.
import QtQuick
import "../core"

Item {
    id: g
    z: -1                             // under the delegates, so their numbers stay on top

    required property var model       // [{ id, focused }]
    required property string st       // workspace style
    property bool vert: false
    property real unit: 1             // workspace size setting
    property real gap: 4              // ListView spacing
    property real cross: 10           // centre line across the bar
    property color accent: "white"
    property color textColor: "white"

    readonly property bool stretchy: st === "pills" || st === "liquid" || st === "dots" || ring
    readonly property bool ring: st === "rings"
    readonly property real thick: (st === "squares" ? 16 : st === "numbers" || st === "kanji" ? 20
        : st === "ghost" ? 22 : st === "bubbles" ? 19 : ring ? 14 : 8) * unit

    // Where the highlight belongs. Worked out from slot sizes (the same ones the delegates use),
    // so it does not depend on delegates that are being rebuilt or are still resizing.
    function slot(id, on) {
        const short_ = st === "dots" ? (on ? 18 : 8) : st === "pills" || st === "liquid" ? (on ? 24 : 8) : ring ? (on ? 26 : 14) : 0
        if (short_) return short_ * unit
        if (vert) return 22 * unit
        return (st === "kanji" && id > 10 ? 30 : st === "ghost" ? (on ? 28 : 17) : 22) * unit
    }
    readonly property var place: {
        let at = 0
        for (let i = 0; i < model.length; i++) {
            const on = model[i].focused === true
            const s = slot(model[i].id, on)
            if (on) {
                const len = stretchy ? s : thick
                return { from: at + (s - len) / 2, to: at + (s + len) / 2 }
            }
            at += s + gap
        }
        return null
    }

    property real lo: 0               // edges along the bar
    property real hi: 0
    property real k: 1                // progress of the current move
    property int dir: 1
    property bool placed: false
    readonly property real arc: Math.sin(Math.PI * k)     // 0 -> 1 -> 0 during a move

    function go() {
        const p = place
        if (!p) { placed = false; return }
        if (placed && Math.abs(p.from - loAnim.to) < 0.5 && Math.abs(p.to - hiAnim.to) < 0.5) return
        move.stop()
        if (!placed) {
            lo = p.from; hi = p.to; k = 1
            loAnim.to = p.from; hiAnim.to = p.to
            placed = true
            return
        }
        dir = p.from >= lo ? 1 : -1
        // [leading edge, trailing edge] in ms: unequal times make the shape stretch like a worm
        const t = ({ pills: [280, 420], liquid: [300, 480], numbers: [320, 400], dots: [380, 380],
                     squares: [380, 380], rings: [300, 420], bubbles: [420, 420],
                     kanji: [360, 360], ghost: [420, 420] })[st] || [360, 360]
        loAnim.to = p.from; hiAnim.to = p.to
        loAnim.duration = Motion.bar(dir > 0 ? t[1] : t[0])
        hiAnim.duration = Motion.bar(dir > 0 ? t[0] : t[1])
        kAnim.duration = Motion.bar(Math.max(t[0], t[1]))
        move.start()
    }
    onPlaceChanged: Qt.callLater(g.go)
    Component.onCompleted: go()

    ParallelAnimation {
        id: move
        NumberAnimation { id: loAnim; target: g; property: "lo"; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        NumberAnimation { id: hiAnim; target: g; property: "hi"; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        NumberAnimation { id: kAnim; target: g; property: "k"; from: 0; to: 1 }
    }

    Rectangle {
        id: mark
        visible: g.placed
        readonly property real along: Math.max(g.thick, g.hi - g.lo)
        // liquid thins out while it is stretched
        readonly property real squash: g.st === "liquid" ? 1 - 0.2 * g.arc : 1
        readonly property real w: (g.vert ? g.thick * squash : along)
        readonly property real h: (g.vert ? along : g.thick * squash)
        readonly property real hop: g.st === "dots" ? -2 * g.arc : 0
        width: w; height: h
        x: g.vert ? g.cross - w / 2 + hop : (g.lo + g.hi) / 2 - w / 2
        y: g.vert ? (g.lo + g.hi) / 2 - h / 2 : g.cross - h / 2 + hop
        radius: g.st === "squares" ? 3 : Math.min(w, h) / 2
        color: g.ring ? "transparent" : g.st === "pills" ? Theme.alpha(g.textColor, 0.88) : g.accent
        border.width: g.ring ? 2 : 0
        border.color: g.accent
        scale: g.st === "bubbles" ? 1 + 0.15 * g.arc                         // swells, then settles
             : g.st === "kanji" ? 1 - 0.15 * g.arc : 1                       // dips and pops back
        opacity: g.st === "ghost" ? 1 - 0.3 * g.arc                         // phases through
               : g.st === "bubbles" ? 1 - 0.15 * g.arc : 1
    }
}
