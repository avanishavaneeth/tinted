// RadialMenu.qml - a petal wheel (the "emotion wheel" / dial look from the references).
//
// N rounded petals around a hub. The hovered / keyboard-selected petal grows outward and turns
// into a light pill with dark text; an "armed" petal (confirm-before-run) takes its own tone.
// Used by the power menu and the mode dial; the Focus launcher uses it for pinned apps.
//
//   RadialMenu {
//       model: [{ id: "lock", label: "Lock", glyph: "󰌾", tone: "#e5484d" }]   // tone optional
//       selected: 0; armed: ""; title: "POWER"; subtitle: "62%"
//       onActivated: i => ...
//   }
// A model entry may carry `iconName` (a LineIcon from assets/icons/), `icon` (an image url) or `glyph`.
// `numbered: true` prints 01, 02 ... under each icon (the Quick menu dial).
//
// Petals are drawn as inset polygons stroked with a round join, which gives the big soft corners
// without any shader. Hit-testing is by angle / radius, so the whole wedge is clickable.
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
    id: w

    property var model: []
    property int selected: -1
    property string armed: ""
    property string title: ""
    property string subtitle: ""
    property real size: 420
    property real reveal: 1                 // 0 = petals folded into the hub, 1 = open
    property real gapDeg: 3.5
    property real cornerR: 16
    property real hubFrac: 0.34             // hub radius as a fraction of the wheel radius
    property real grow: 14                  // extra reach of the selected petal
    property bool showLabels: true
    property bool numbered: false
    signal activated(int index)
    signal hovered(int index)

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    readonly property int n: model ? model.length : 0
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real rOut: Math.min(width, height) / 2 - grow - 2
    readonly property real rIn: rOut * hubFrac + 8

    function pt(r, a) {
        const t = a * Math.PI / 180
        return Qt.point(w.cx + r * Math.cos(t), w.cy + r * Math.sin(t))
    }
    // outline of petal i, extended by `ext` px at the outer edge
    function wedge(i, ext) {
        if (w.n < 1) return []
        const step = 360 / w.n
        const mid = -90 + (i + 0.5) * step
        const a0 = mid - step / 2 + w.gapDeg / 2
        const a1 = mid + step / 2 - w.gapDeg / 2
        const cr = w.cornerR
        const outer = w.rIn + (w.rOut + ext - w.rIn) * w.reveal
        const r0 = w.rIn + cr
        const r1 = outer - cr
        if (r1 <= r0 + 1) return []
        const d0 = cr / r0 * 180 / Math.PI
        const d1 = cr / r1 * 180 / Math.PI
        if (a1 - d1 <= a0 + d1 || a1 - d0 <= a0 + d0) return []
        const pts = []
        const steps = Math.max(6, Math.ceil((a1 - a0) / 4))
        for (let k = 0; k <= steps; k++) pts.push(w.pt(r1, a0 + d1 + (a1 - a0 - 2 * d1) * k / steps))
        for (let k = 0; k <= steps; k++) pts.push(w.pt(r0, a1 - d0 - (a1 - a0 - 2 * d0) * k / steps))
        pts.push(pts[0])
        return pts
    }
    // which petal is under (x, y); -1 for the hub or outside the wheel
    function hit(x, y) {
        const dx = x - w.cx, dy = y - w.cy
        const r = Math.sqrt(dx * dx + dy * dy)
        if (w.n < 1 || r < w.rIn - 4 || r > w.rOut + w.grow) return -1
        let a = Math.atan2(dy, dx) * 180 / Math.PI + 90      // 0 = straight up, clockwise
        a = ((a % 360) + 360) % 360
        return Math.min(w.n - 1, Math.floor(a / (360 / w.n)))
    }

    // all petals in one multisampled layer
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.samples: 4

        Repeater {
            model: w.model
            delegate: Shape {
                id: petal
                required property var modelData
                required property int index
                anchors.fill: parent
                readonly property bool picked: w.selected === index
                readonly property bool isArmed: w.armed !== "" && w.armed === modelData.id
                property real ext: (picked || isArmed) ? w.grow : 0
                Behavior on ext { NumberAnimation { duration: Motion.ms(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                // opaque on purpose: stroke and fill overlap, a translucent colour would show a ring
                readonly property color base: Qt.tint(Look.cardSolid, Theme.alpha(Theme.cFg, 0.16))
                property color fillCol: isArmed ? (modelData.tone || Look.accent) : (picked ? Theme.cFg : base)
                Behavior on fillCol { ColorAnimation { duration: Motion.ms(240) } }

                ShapePath {
                    strokeWidth: w.cornerR * 2
                    strokeColor: petal.fillCol
                    fillColor: petal.fillCol
                    joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: w.wedge(petal.index, petal.ext) }
                }
            }
        }
    }

    // petal contents
    Repeater {
        model: w.model
        delegate: Item {
            id: lab
            required property var modelData
            required property int index
            readonly property bool picked: w.selected === index
            readonly property bool isArmed: w.armed !== "" && w.armed === modelData.id
            readonly property real mid: (-90 + (index + 0.5) * 360 / Math.max(1, w.n)) * Math.PI / 180
            property real rm: w.rIn + (w.rOut - w.rIn) * 0.52 + ((picked || isArmed) ? w.grow * 0.5 : 0)
            x: w.cx + rm * Math.cos(mid) * w.reveal - width / 2
            y: w.cy + rm * Math.sin(mid) * w.reveal - height / 2
            width: 96; height: 70
            opacity: w.reveal
            readonly property color ink: (picked || isArmed) ? (isArmed ? "#ffffff" : Theme.cBg) : Theme.cFg
            Behavior on rm { NumberAnimation { duration: Motion.ms(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

            Column {
                anchors.centerIn: parent
                spacing: 4
                Text {
                    visible: lab.modelData.glyph !== undefined && lab.modelData.glyph !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: lab.modelData.glyph || ""
                    color: lab.ink
                    font.pixelSize: 30
                    Behavior on color { ColorAnimation { duration: Motion.ms(240) } }
                }
                LineIcon {
                    visible: !!lab.modelData.iconName
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: lab.modelData.iconName || ""
                    color: lab.ink
                    size: 30
                    Behavior on color { ColorAnimation { duration: Motion.panel(160) } }
                }
                Text {
                    visible: w.numbered
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: (lab.index + 1 < 10 ? "0" : "") + (lab.index + 1)
                    color: lab.ink
                    opacity: 0.6
                    font.family: Look.font
                    font.pixelSize: 10
                    font.letterSpacing: 1
                }
                Image {
                    visible: !!lab.modelData.icon
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 34; height: 34
                    sourceSize: Qt.size(68, 68)
                    source: lab.modelData.icon || ""
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    visible: w.showLabels
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: lab.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: lab.isArmed ? "Click again" : (lab.modelData.label || "")
                    color: lab.ink
                    font.family: Look.font
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    Behavior on color { ColorAnimation { duration: Motion.ms(240) } }
                }
            }
        }
    }

    // hub
    Rectangle {
        width: w.rIn * 2 - 22; height: width
        radius: width / 2
        x: w.cx - width / 2; y: w.cy - height / 2
        color: Look.cardSolid
        scale: 0.6 + 0.4 * w.reveal
        opacity: w.reveal
        Column {
            id: hubText
            anchors.centerIn: parent
            width: parent.width - 40
            spacing: 4
            Text {
                visible: w.title !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: Look.micro(w.title)
                color: Look.inkFaint
                font.family: Look.font; font.pixelSize: Look.microSize; font.letterSpacing: Look.microSpacing
            }
            Text {
                visible: w.subtitle !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                fontSizeMode: Text.Fit          // long text shrinks to fit the hub instead of spilling over the petals
                minimumPixelSize: 12
                elide: Text.ElideRight
                height: 56
                verticalAlignment: Text.AlignVCenter
                text: w.subtitle
                onTextChanged: subtitleIn.restart()
                NumberAnimation on opacity { id: subtitleIn; from: 0; to: 1; duration: Motion.ms(240) }
                color: Look.ink
                font.family: Look.font; font.pixelSize: 20; font.weight: Font.Light
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: w.hit(mouseX, mouseY) >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPositionChanged: m => { const i = w.hit(m.x, m.y); if (i >= 0) { w.selected = i; w.hovered(i) } }
        onClicked: m => { const i = w.hit(m.x, m.y); if (i >= 0) w.activated(i) }
    }
}
