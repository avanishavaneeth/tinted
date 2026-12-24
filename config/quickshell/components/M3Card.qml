// M3Card.qml - the draggable tile every desktop widget lives in.
// Material 3 surface: solid tonal container, big rounded corners, primary accent.
//
//   * hover      the card leans toward the pointer (soft 3D tilt, springs back)
//   * enter      fades and scales in once
//   * drag       (edit mode) lifts slightly while you carry it
// Clicking does not jiggle the card.
//
// In edit mode: drag anywhere to move, drag the corner to resize, tap the X to remove.
// Outside edit mode the card is inert chrome and its content gets the input.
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
    id: card

    property bool editMode: false
    property real minW: 160
    property real minH: 110
    property bool snapping: false
    // bare: the widget draws its own surface (e.g. the round clock), so no tile behind it.
    property bool bare: false
    // pickable: shows a "choose picture" button in edit mode (photo widget).
    property bool pickable: false
    property int appearDelay: 0
    default property alias content: body.data
    // Shell look (Quickshell-wide)
    readonly property bool shellShadows: BarSettings.shadows
    readonly property bool shellTransparent: BarSettings.transparent
    readonly property bool shellBlur: BarSettings.blur
    readonly property bool shellOpaque: !BarSettings.transparent

    signal dragStarted()
    signal moved(real nx, real ny)
    signal resized(real nw, real nh)
    signal removeRequested()
    signal pickRequested()

    // ---- hide to corner: slide diagonally + fade out, back again when the corner is touched ----
    property bool away: false         // hidden right now
    property real awayX: 0            // distance to travel off screen
    property real awayY: 0
    property real gone: away ? 1 : 0
    Behavior on gone { NumberAnimation { duration: card.away ? Motion.sheetOutMs : Motion.sheetInMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    property real intro: 0

    function snap(v) { return Math.round(v / M3.grid) * M3.grid }
    function _snapDone() { snapping = true; snapTimer.restart() }

    // ---- hover lean: spring toward the pointer ----------------------------------------------------
    property real tx: 0;  property real ty: 0;  property real vtx: 0; property real vty: 0   // tilt (deg)
    property real tgtX: 0; property real tgtY: 0
    property real hx: 0;  property real hy: 0     // pointer inside the card, -1..1, smoothed (for parallax)
    property real hoverX: 0; property real hoverY: 0
    property bool hovered: false
    property bool physActive: false
    function wake() { physActive = true }
    function step(dt) {
        var v = vtx + (-190 * (tx - tgtX) - 17 * vtx) * dt
        tx += v * dt; vtx = v
        v = vty + (-190 * (ty - tgtY) - 17 * vty) * dt
        ty += v * dt; vty = v
        var ahx = hovered ? hoverX : 0, ahy = hovered ? hoverY : 0
        hx += (ahx - hx) * Math.min(1, dt * 12)
        hy += (ahy - hy) * Math.min(1, dt * 12)
        var e = Math.abs(tx - tgtX) + Math.abs(ty - tgtY) + Math.abs(vtx) * 0.05 + Math.abs(vty) * 0.05
              + Math.abs(hx - ahx) + Math.abs(hy - ahy)
        if (e < 0.04 && !hovered) { tx = tgtX; ty = tgtY; vtx = vty = 0; physActive = false }
    }
    FrameAnimation {
        running: card.physActive
        onTriggered: card.step(Math.min(0.033, frameTime))
    }

    // ---- entry: fade + scale in, staggered ------------------------------------------------------
    scale: 0.9
    opacity: intro * (1 - gone)
    transformOrigin: Item.Center
    Component.onCompleted: appear.start()

    SequentialAnimation {
        id: appear
        PauseAnimation { duration: Motion.ms(card.appearDelay) }
        ParallelAnimation {
            NumberAnimation { target: card; property: "scale"; to: 1; duration: Motion.ms(420)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: card; property: "intro"; to: 1; duration: Motion.ms(240) }
        }
    }

    // Lift while dragging (separate from the entry animation so they don't fight).
    property real lift: drag.active ? 1.03 : (hovered && !editMode ? 1.012 : 1.0)
    Behavior on lift { NumberAnimation { duration: Motion.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

    transform: [
        Translate { x: card.gone * card.awayX; y: card.gone * card.awayY },
        Rotation { origin.x: card.width / 2; origin.y: card.height / 2
                   axis: Qt.vector3d(0, 1, 0); angle: card.ty },
        Rotation { origin.x: card.width / 2; origin.y: card.height / 2
                   axis: Qt.vector3d(1, 0, 0); angle: card.tx },
        Scale { origin.x: card.width / 2; origin.y: card.height / 2
                xScale: card.lift; yScale: card.lift }
    ]

    Behavior on x { enabled: card.snapping; NumberAnimation { duration: Motion.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    Behavior on y { enabled: card.snapping; NumberAnimation { duration: Motion.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    Behavior on width  { enabled: card.snapping; NumberAnimation { duration: Motion.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    Behavior on height { enabled: card.snapping; NumberAnimation { duration: Motion.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    Timer { id: snapTimer; interval: 260; onTriggered: card.snapping = false }

    // Tile surface — respects Shell look sliders (shadows, transparency, blur)
    Rectangle {
        anchors.fill: parent
        radius: NothingStyle.corner
        color: NothingStyle.a(NothingStyle.black, BarSettings.panelAlpha)
        visible: !card.bare
        antialiasing: true
        layer.enabled: card.shellShadows && !card.bare && (card.hovered || drag.active)
        layer.effect: MultiEffect {
            shadowEnabled: card.shellShadows && !card.bare && (card.hovered || drag.active)
            shadowColor: "#000000"
            shadowOpacity: Surface.shadowOpacity
            shadowBlur: BarSettings.shadowSize
            shadowVerticalOffset: BarSettings.shadowLength
            shadowHorizontalOffset: 0
            autoPaddingEnabled: true
        }
    }

    // Content slot: inert while editing so drags never press a button by accident.
    Item {
        id: body
        anchors.fill: parent
        enabled: !card.editMode
    }

    // Hover: lean toward the pointer.
    HoverHandler {
        enabled: !card.editMode
        onHoveredChanged: {
            card.hovered = hovered
            if (!hovered) { card.tgtX = 0; card.tgtY = 0; card.hoverX = 0; card.hoverY = 0 }
            card.wake()
        }
        onPointChanged: {
            if (!hovered) return
            var nx = (point.position.x / Math.max(1, card.width)) * 2 - 1
            var ny = (point.position.y / Math.max(1, card.height)) * 2 - 1
            card.hoverX = nx; card.hoverY = ny
            card.tgtY = nx * 7
            card.tgtX = -ny * 7
            card.wake()
        }
    }

    // Edit-mode outline
    Rectangle {
        anchors.fill: parent
        radius: NothingStyle.corner
        color: card.editMode ? NothingStyle.a(NothingStyle.red, 0.06) : "transparent"
        border.width: card.editMode ? 2 : 0
        border.color: drag.active ? NothingStyle.red : NothingStyle.a(NothingStyle.red, 0.7)
        visible: card.editMode
        antialiasing: true
    }

    DragHandler {
        id: drag
        target: card
        enabled: card.editMode
        cursorShape: Qt.SizeAllCursor
        xAxis.minimum: 0
        xAxis.maximum: Math.max(0, (card.parent ? card.parent.width : 0) - card.width)
        yAxis.minimum: 0
        yAxis.maximum: Math.max(0, (card.parent ? card.parent.height : 0) - card.height)
        onActiveChanged: {
            if (active) { card.dragStarted(); return }
            card._snapDone()
            card.x = Math.max(0, card.snap(card.x))
            card.y = Math.max(0, card.snap(card.y))
            card.moved(card.x, card.y)
        }
    }

    // Small round edit buttons (remove / pick picture)
    component EditButton: Rectangle {
        id: eb
        property string glyph
        property bool danger: false
        signal clicked()
        visible: card.editMode
        width: 30; height: 30; radius: Theme.r(15)
        color: ebArea.containsMouse ? (danger ? NothingStyle.red : NothingStyle.white) : NothingStyle.raised
        border.width: 1; border.color: NothingStyle.red
        scale: ebArea.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on color { ColorAnimation { duration: Motion.ms(120) } }
        Text {
            anchors.centerIn: parent
            text: eb.glyph
            font.family: M3.font; font.pixelSize: 13
            color: ebArea.containsMouse ? (eb.danger ? NothingStyle.accentInk : NothingStyle.black) : NothingStyle.white
        }
        MouseArea {
            id: ebArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: eb.clicked()
        }
    }
    EditButton {
        glyph: "\uf00d"; danger: true
        anchors { top: parent.top; right: parent.right; topMargin: 10; rightMargin: 10 }
        onClicked: card.removeRequested()
    }
    EditButton {
        glyph: "\uf03e"
        visible: card.editMode && card.pickable
        anchors { top: parent.top; right: parent.right; topMargin: 10; rightMargin: 48 }
        onClicked: card.pickRequested()
    }

    // Resize handle (bottom-right): three dots on the diagonal
    Item {
        id: grip
        visible: card.editMode
        width: 36; height: 36
        anchors { right: parent.right; bottom: parent.bottom }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                width: 5; height: 5; radius: Theme.r(2.5)
                color: index === 2 ? NothingStyle.red : NothingStyle.white
                x: grip.width - 12 - index * 8
                y: grip.height - 12 - index * 8
                scale: gripArea.pressed ? 1.4 : 1
                Behavior on scale { NumberAnimation { duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            }
        }
        MouseArea {
            id: gripArea
            anchors.fill: parent
            cursorShape: Qt.SizeFDiagCursor
            property real sx; property real sy; property real sw; property real sh
            onPressed: m => {
                var p = mapToItem(card.parent, m.x, m.y)
                sx = p.x; sy = p.y; sw = card.width; sh = card.height
            }
            onPositionChanged: m => {
                if (!pressed) return
                var p = mapToItem(card.parent, m.x, m.y)
                var maxW = card.parent ? card.parent.width - card.x : 4000
                var maxH = card.parent ? card.parent.height - card.y : 4000
                card.width  = Math.min(maxW, Math.max(card.minW, sw + p.x - sx))
                card.height = Math.min(maxH, Math.max(card.minH, sh + p.y - sy))
            }
            onReleased: {
                card._snapDone()
                card.width  = Math.max(card.minW, card.snap(card.width))
                card.height = Math.max(card.minH, card.snap(card.height))
                card.resized(card.width, card.height)
            }
        }
    }
}
