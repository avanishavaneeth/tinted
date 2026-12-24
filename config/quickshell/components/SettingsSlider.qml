// SettingsSlider.qml - drag or click to set a number. Moves instantly, applies live.
//   SettingsSlider { value: x; from: 0; to: 10; onMoved: v => apply(v) }
//
// * `moved`      fires while dragging, at most every `throttleMs` (the newest value always wins)
// * `committed`  fires once on release, only if the last `moved` was not already that value
// The slider shows its own value while the mouse is down, so a slow apply never makes the
// thumb jump back; afterwards it follows `value` again (the owner updates it optimistically).
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Item {
    id: sl
    property real value: 0
    property real from: 0
    property real to: 100
    property real step: 1
    property int decimals: 0
    property real displayScale: 1          // 100 turns 0.85 into "85"
    property string suffix: ""
    property int throttleMs: 70
    property int trackWidth: 168
    signal moved(real v)
    signal committed(real v)

    implicitWidth: trackWidth + 62
    implicitHeight: 32
    width: implicitWidth
    height: implicitHeight
    opacity: enabled ? 1 : 0.4

    property real shown: value
    onValueChanged: if (!ma.pressed) shown = value

    readonly property real frac: to > from ? Math.max(0, Math.min(1, (shown - from) / (to - from))) : 0
    readonly property real thumbR: 11

    function snap(v) {
        const n = Math.round((v - from) / step)
        return Math.max(from, Math.min(to, Number((from + n * step).toFixed(4))))
    }

    property real _pending: 0
    property bool _dirty: false
    property real _last: NaN
    Timer {
        id: tick
        interval: sl.throttleMs
        onTriggered: if (sl._dirty) { sl._dirty = false; sl._last = sl._pending; sl.moved(sl._pending); tick.start() }
    }
    function _emit(v) {
        _pending = v
        if (tick.running) { _dirty = true; return }
        _last = v
        sl.moved(v)
        tick.start()
    }
    function _set(x) {
        const span = track.width - thumbR * 2
        const f = span > 0 ? Math.max(0, Math.min(1, (x - thumbR) / span)) : 0
        const v = snap(from + f * (to - from))
        if (v === shown) return
        shown = v
        _emit(v)
    }

    // ---- track ------------------------------------------------------------------
    Item {
        id: track
        x: 0
        width: sl.trackWidth
        height: parent.height

        Rectangle {
            id: rail
            anchors.verticalCenter: parent.verticalCenter
            x: sl.thumbR
            width: parent.width - sl.thumbR * 2
            height: 6
            radius: 3
            color: M3.surfaceContainerHigh
            border.width: 1
            border.color: M3.outlineVariant

            Rectangle {
                width: parent.width * sl.frac
                height: parent.height
                radius: 3
                color: M3.primary
                Behavior on width {
                    enabled: !ma.pressed
                    NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                }
            }
        }

        Rectangle {
            id: thumb
            width: ma.pressed ? 24 : (ma.containsMouse ? 22 : 20)
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: sl.thumbR + (parent.width - sl.thumbR * 2) * sl.frac - width / 2
            color: M3.primary
            border.width: 3
            border.color: M3.surface
            Behavior on width { NumberAnimation { duration: Motion.ms(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
            Behavior on x {
                enabled: !ma.pressed
                NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            enabled: sl.enabled
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => sl._set(mouse.x)
            onPositionChanged: mouse => { if (pressed) sl._set(mouse.x) }
            onReleased: {
                tick.stop()
                sl._dirty = false
                if (sl._last !== sl.shown) { sl._last = sl.shown; sl.committed(sl.shown) }
            }
        }
    }

    // ---- value label ------------------------------------------------------------
    Text {
        anchors.left: track.right
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: sl.width - sl.trackWidth - 10
        horizontalAlignment: Text.AlignRight
        text: (sl.shown * sl.displayScale).toFixed(sl.decimals) + sl.suffix
        font.family: M3.font
        font.pixelSize: 13
        font.weight: Font.Medium
        color: ma.pressed ? M3.primary : M3.surfaceText
        Behavior on color { ColorAnimation { duration: Motion.ms(120) } }
    }
}
