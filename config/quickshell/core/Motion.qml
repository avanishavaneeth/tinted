// Motion.qml - the one place that defines how everything in the shell moves.
//
// SPEED MODEL (higher = faster):
//     speed = Settings > Appearance > Animation   (BarSettings.speed; reduced motion = 3x)
//   One dial for the whole shell: panels, bar and widgets all follow it, in every mode.
//
// Use ONE helper per kind of motion so every animation obeys the same dial:
//     duration: Motion.ms(200)        generic (global speed only)
//     duration: Motion.panel(260)     panels, drawers, menus
//     duration: Motion.bar(180)       the bar and its pills
//     duration: Motion.widget(220)    desktop widgets
//     duration: Motion.loop(9000)     ambient loops (shimmer, pulse); scaled gently, off when reduced
//     SpringAnimation { spring: Motion.k(3.4); damping: Motion.d(0.27) }   springs keep their feel at any speed
//     Motion.stagger(70)              per-item delay in staggered entrances (0 when very fast)
//
//     easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
pragma Singleton
import Quickshell
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Singleton {
    // ---- curves: cubic Beziers [x1, y1, x2, y2, 1, 1] ----------------------------
    readonly property var decel: [0.32, 0.72, 0.0, 1.0, 1, 1]      // arriving: the iOS sheet curve
    readonly property var accel: [0.4, 0.0, 0.6, 1.0, 1, 1]       // leaving: even, no snap
    readonly property var inOut: [0.45, 0.0, 0.15, 1.0, 1, 1]      // travelling
    readonly property var spring: decel                            // no overshoot: everything settles the same way
    readonly property var emphasizedDecel: [0.05, 0.7, 0.1, 1.0, 1, 1]
    readonly property var panelDecel: decel
    readonly property var panelAccel: accel

    // ---- speed ---------------------------------------------------------------------
    function _clamp(v) { return Math.max(0.25, Math.min(6, v)) }
    readonly property real speed: _clamp(Number(BarSettings.speed) * (Preferences.reducedMotion ? 3 : 1))
    readonly property real panelSpeed: speed
    readonly property real barSpeed: speed
    readonly property real widgetSpeed: speed
    readonly property bool fast: speed >= 2
    readonly property bool ambient: !Preferences.reducedMotion && !Preferences.focusMode

    function _t(n, s) { return Math.max(0, Math.round(n / s)) }
    function ms(n) { return _t(n, speed) }
    function panel(n) { return _t(n, panelSpeed) }
    function bar(n) { return _t(n, barSpeed) }
    function widget(n) { return _t(n, widgetSpeed) }
    function loop(n) { return Math.round(n / Math.sqrt(speed)) }
    function stagger(n) { return speed >= 3 ? 0 : _t(n, speed) }
    // spring stiffness scales with speed^2, damping with speed: same bounce, faster clock
    function k(v) { return v * speed * speed }
    function d(v) { return v * speed }

    readonly property real overshoot: 0.5
    // edge sheets (Slide setting): one timing for every panel, so they all feel alike
    readonly property int sheetInMs: panel(480)
    readonly property int sheetOutMs: panel(360)
    // 0 = floating, 1 = docked to the edge. Glides when the Slide switch is flipped.
    property real dock: BarSettings.slide ? 1 : 0
    Behavior on dock { NumberAnimation { duration: panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: decel } }
    readonly property int panelOpenMs: panel(480)
    readonly property int panelCloseMs: panel(260)
    readonly property int handoffOpenMs: panel(560)
    readonly property int handoffCloseMs: panel(300)
}
