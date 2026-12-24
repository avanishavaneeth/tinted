// MorphReveal.qml — wraps a panel's content and animates it in/out.
//
// • Plain open/close: the panel grows from `openPivot` using the openScale /
//   openX / openY start state (so each panel can keep "grows out of the bar").
// • Hand-off (another panel was open): this panel MORPHS out of the previous
//   panel's rectangle — position, width and height — while the previous one
//   sinks, blurs and fades. Two layer surfaces, read as one shape changing.
//
// Requirements:
//  • The PanelWindow is fullscreen (anchored to all four edges, ExclusionMode
//    Ignore) so window coordinates are screen coordinates and the morph is not
//    clipped by a small window. Use `mask: Region { item: ... }` so clicks
//    outside the card still reach the apps below.
//  • `originItem` is an UNTRANSFORMED slot item that lives outside this
//    component (a sibling), holding the card's real position and size.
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
    id: m

    required property string name
    property bool shown: false
    property Item originItem: m
    property point windowOffset: Qt.point(0, 0)
    property string screenName: ""
    property bool blurOnHandoff: true
    property bool fromBar: false   // grow out of (and sink back into) the bar clock
    // Slide setting: the panel travels in from this edge (no fade, scale or morph).
    property string slideFrom: ""  // top | bottom | left | right
    readonly property bool sliding: BarSettings.slide && slideFrom !== ""
    property real slideX: 0
    property real slideY: 0

    // Plain open/close (no other panel involved).
    // Pivot is a fraction of originItem: (0,0) top-left … (1,1) bottom-right.
    property real openScaleX: 0.94
    property real openScaleY: 0.94
    property real openX: 0
    property real openY: 14
    property point openPivot: Qt.point(0.5, 0.5)
    property int openDuration: Motion.panelOpenMs
    property int closeDuration: Motion.panelCloseMs

    default property alias content: visual.data

    // 0 = hidden, 1 = fully open. Bind window visibility to `shown || t > 0`.
    property real t: 0
    readonly property bool busy: animIn.running || animOut.running
    property bool entering: false
    property bool handoff: false

    // State at t = 0.
    property real fromSX: 1
    property real fromSY: 1
    property real fromX: 0
    property real fromY: 0
    property real pivotX: width / 2
    property real pivotY: height / 2

    signal opened()
    signal closed()

    function publish() {
        if (!originItem || originItem.width <= 0) return
        const p = originItem.mapToItem(null, 0, 0)
        PanelSwitcher.register(name, {
            x: p.x + windowOffset.x, y: p.y + windowOffset.y,
            w: originItem.width, h: originItem.height,
            screen: screenName
        })
    }

    function _plain(ref, rw, rh) {
        pivotX = ref.x + rw * openPivot.x
        pivotY = ref.y + rh * openPivot.y
        fromSX = openScaleX
        fromSY = openScaleY
        fromX = openX
        fromY = openY
    }

    // true while the panel grows out of / sinks into the bar: a water-drop spring instead of a plain scale
    property bool liquid: false
    readonly property real tY: liquid && t <= 1 ? 1 - Math.pow(1 - t, 2.2) : t
    readonly property real tX: liquid && t <= 1 ? t * t * (3 - 2 * t) : t

    function _start() {
        liquid = false
        const ref = originItem.mapToItem(m, 0, 0)
        const rw = Math.max(1, originItem.width), rh = Math.max(1, originItem.height)

        if (sliding) {
            const w = originItem.width, h = originItem.height
            slideX = slideFrom === "left" ? -(ref.x + w + 40) : slideFrom === "right" ? width - ref.x + 40 : 0
            slideY = slideFrom === "top" ? -(ref.y + h + 40) : slideFrom === "bottom" ? height - ref.y + 40 : 0
            entering = shown
            handoff = false
            const go = shown ? animIn : animOut
            animIn.stop(); animOut.stop()
            go.easing.bezierCurve = Motion.decel
            go.duration = shown ? Motion.sheetInMs : Motion.sheetOutMs
            go.restart()
            return
        }

        if (shown) {
            entering = true
            const prev = PanelSwitcher.previous
            const o = prev !== "" && prev !== name ? PanelSwitcher.originFor(prev) : (fromBar ? PanelSwitcher.originFor("bar") : null)
            handoff = !!o && o.w > 0 && (!o.screen || !screenName || o.screen === screenName)
            liquid = handoff && fromBar && !(prev !== "" && prev !== name)
            animIn.easing.bezierCurve = Motion.panelDecel
            if (handoff) {
                // Start exactly on top of the previous panel's rectangle.
                pivotX = ref.x + rw / 2
                pivotY = ref.y + rh / 2
                const local = m.mapFromItem(null, o.x - windowOffset.x, o.y - windowOffset.y)
                fromSX = Math.max(0.04, Math.min(2.5, o.w / rw))
                fromSY = Math.max(0.04, Math.min(2.5, o.h / rh))
                fromX = local.x + o.w / 2 - pivotX
                fromY = local.y + o.h / 2 - pivotY
            } else {
                _plain(ref, rw, rh)
            }
            animOut.stop()
            animIn.duration = Motion.panel(liquid ? 380 : handoff ? Motion.handoffOpenMs : openDuration)
            animIn.restart()
        } else {
            entering = false
            handoff = PanelSwitcher.active !== "" && PanelSwitcher.active !== name
            if (handoff) {
                pivotX = ref.x + rw / 2
                pivotY = ref.y + rh / 2
                fromSX = 0.9; fromSY = 0.9; fromX = 0; fromY = 0
            } else {
                _plain(ref, rw, rh)
                const b = fromBar && PanelSwitcher.active === "" ? PanelSwitcher.originFor("bar") : null
                if (b && (!screenName || b.screen === screenName)) {
                    pivotX = ref.x + rw / 2
                    pivotY = ref.y + rh / 2
                    const at = m.mapFromItem(null, b.x - windowOffset.x, b.y - windowOffset.y)
                    fromSX = Math.max(0.04, b.w / rw)
                    fromSY = Math.max(0.04, b.h / rh)
                    fromX = at.x + b.w / 2 - pivotX
                    fromY = at.y + b.h / 2 - pivotY
                    liquid = true
                }
            }
            animIn.stop()
            animOut.easing.bezierCurve = liquid ? Motion.inOut : Motion.panelAccel
            animOut.duration = Motion.panel(liquid ? 460 : handoff ? Motion.handoffCloseMs : closeDuration)
            animOut.restart()
        }
    }

    // Deferred one tick: the window has its real size and the switcher has
    // finished updating `previous` / `active` by then.
    onShownChanged: Qt.callLater(m._start)

    Connections {
        target: PanelSwitcher
        function onAboutToSwitch(from, to) { if (from === m.name && m.shown) m.publish() }
    }

    // Emphasized decelerate: arrives quickly, settles softly.
    NumberAnimation {
        id: animIn
        target: m; property: "t"; to: 1
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.panelDecel
        onFinished: { m.publish(); m.opened() }
    }
    // Emphasized accelerate: leaves quickly, no braking.
    NumberAnimation {
        id: animOut
        target: m; property: "t"; to: 0
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.panelAccel
        onFinished: m.closed()
    }

    Item {
        id: visual
        anchors.fill: parent
        visible: m.t > 0
        opacity: m.sliding ? 1 : m.entering ? Math.min(1, m.t * 1.7) : m.t
        transform: [
            Scale {
                origin.x: m.pivotX; origin.y: m.pivotY
                xScale: m.sliding ? 1 : m.fromSX + (1 - m.fromSX) * m.tX
                yScale: m.sliding ? 1 : m.fromSY + (1 - m.fromSY) * m.tY
            },
            Translate { x: (m.sliding ? m.slideX : m.fromX) * (1 - (m.sliding ? m.t : m.tX)); y: (m.sliding ? m.slideY : m.fromY) * (1 - (m.sliding ? m.t : m.tY)) }
        ]
        layer.enabled: m.blurOnHandoff && m.handoff && !m.entering && m.busy
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 40
            blur: Math.min(1, (1 - m.t) * 1.4)
        }
    }
}
