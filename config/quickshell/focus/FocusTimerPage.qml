// FocusTimerPage.qml - the Pomodoro screen: a ring that empties as the stretch runs, big light
// digits, presets and three round controls. The gear reveals lengths and a label field.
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
    id: page

    readonly property var fs: FocusState
    property bool custom: false          // the gear: show lengths and the label field
    readonly property int filledDots: fs.done > 0 && fs.done % fs.every === 0 ? fs.every : fs.done % fs.every
    readonly property color ringColor: fs.isFocus ? Look.accent : Theme.alpha(Look.ink, 0.72)

    // ---- entrance: parts rise in one after another each time the page is shown ----
    property real enter: 0
    function _e(lo) { return Math.max(0, Math.min(1, (enter - lo) / 0.55)) }
    onVisibleChanged: if (visible) { enter = 0; intro.restart() }
    NumberAnimation { id: intro; target: page; property: "enter"; from: 0; to: 1; running: true
                      duration: Motion.panel(720); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

    // ---- presets -----------------------------------------------------------------
    Row {
        id: presets
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 8
        opacity: page._e(0)
        transform: Translate { y: (1 - page._e(0)) * -14 }
        Repeater {
            model: fs.presets
            delegate: FocusButton {
                required property var modelData
                size: 34
                label: modelData.label
                selected: fs.preset === modelData.id
                onClicked: fs.usePreset(modelData.id)
            }
        }
    }

    FocusButton {
        glyph: "󰒓"; size: 34; fontSize: 15
        selected: page.custom
        anchors.verticalCenter: presets.verticalCenter
        anchors.left: presets.right; anchors.leftMargin: 14
        onClicked: page.custom = !page.custom
    }

    // ---- ring ----------------------------------------------------------------------
    Item {
        id: ringBox
        width: 264; height: 264
        opacity: page._e(0.15)
        scale: 0.88 + 0.12 * page._e(0.15)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: presets.bottom
        anchors.topMargin: page.custom ? 18 : 48
        Behavior on anchors.topMargin { NumberAnimation { duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }

        // Eight rounded petals (the wheel from the reference). Each petal is one eighth of the
        // stretch: a light wedge inside a dark one that shrinks as time passes (Flow: it grows).
        Canvas {
            id: petals
            anchors.fill: parent
            readonly property int n: 8
            readonly property bool grow: fs.flow && fs.isFocus
            property real prog: fs.untouched ? 0 : fs.progress
            property color lit: Look.pillOn
            property color dim: Look.tonal
            property color hot: Look.accent
            // a very slow breath while the timer runs (off with Reduce motion and in Focus mode)
            property real breath: 0
            scale: 1 + 0.012 * breath
            SequentialAnimation on breath {
                running: fs.running && Motion.ambient
                loops: Animation.Infinite
                NumberAnimation { to: 1; duration: Motion.loop(2600); easing.type: Easing.InOutSine }
                NumberAnimation { to: 0; duration: Motion.loop(2600); easing.type: Easing.InOutSine }
            }
            Behavior on prog { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.Linear } }
            onProgChanged: requestPaint()
            onLitChanged: requestPaint()
            onDimChanged: requestPaint()
            onHotChanged: requestPaint()
            onGrowChanged: requestPaint()
            Component.onCompleted: requestPaint()

            function wedge(ctx, cx, cy, r0, r1, a0, a1, rd, color) {
                const ir0 = r0 + rd, ir1 = r1 - rd
                if (ir1 <= ir0) return
                const ad = rd / ((ir0 + ir1) / 2)
                ctx.beginPath()
                ctx.arc(cx, cy, ir1, a0 + ad, a1 - ad, false)
                ctx.arc(cx, cy, ir0, a1 - ad, a0 + ad, true)
                ctx.closePath()
                ctx.fillStyle = color; ctx.strokeStyle = color
                ctx.lineWidth = rd * 2; ctx.lineJoin = "round"
                ctx.fill(); ctx.stroke()
            }
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const cx = width / 2, cy = height / 2, R1 = width / 2 - 3, R0 = R1 * 0.62
                const gap = 0.07, step = 2 * Math.PI / n
                for (let i = 0; i < n; i++) {
                    const a0 = -Math.PI / 2 + i * step + gap / 2, a1 = -Math.PI / 2 + (i + 1) * step - gap / 2
                    wedge(ctx, cx, cy, R0, R1, a0, a1, 11, dim.toString())
                    const f = Math.max(0, Math.min(1, prog * n - i))          // how much of this petal has elapsed
                    const lightFrac = grow ? f : 1 - f
                    if (lightFrac > 0.02) {
                        const r1 = R0 + (R1 - R0) * lightFrac
                        const active = f > 0 && f < 1
                        wedge(ctx, cx, cy, R0, r1, a0 + 0.02, a1 - 0.02, 8, (active ? hot : lit).toString())
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: 4
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Look.micro(fs.phaseLabel + (fs.running ? "" : (fs.untouched ? "" : "  ·  paused")))
                color: fs.isFocus ? Look.accent : Look.inkDim
                Behavior on color { ColorAnimation { duration: Motion.panel(300) } }
                font.family: Appearance.font
                font.pixelSize: Look.microSize
                font.letterSpacing: Look.microSpacing
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: fs.display
                color: Look.ink
                font.family: Appearance.font
                font.pixelSize: fs.display.length > 5 ? 30 : 38
                font.weight: Font.Light
                id: digits
                onTextChanged: tick.restart()
                transform: Translate { id: tickShift }
                ParallelAnimation {
                    id: tick
                    NumberAnimation { target: digits; property: "opacity"; from: 0.75; to: 1; duration: Motion.panel(220) }
                    NumberAnimation { target: tickShift; property: "y"; from: -4; to: 0; duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                }
            }
            Row {   // one dot per stretch in the round, filled once done
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 7
                Repeater {
                    model: fs.every
                    delegate: Rectangle {
                        required property int index
                        width: 8; height: 8; radius: 4
                        color: index < page.filledDots ? Look.accent : Look.tonalHot
                        Behavior on color { ColorAnimation { duration: Motion.panel(200) } }
                    }
                }
            }
        }
    }

    // ---- controls ------------------------------------------------------------------
    Row {
        id: controls
        anchors.top: ringBox.bottom
        anchors.topMargin: 16
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 18
        opacity: page._e(0.4)
        transform: Translate { y: (1 - page._e(0.4)) * 16 }
        FocusButton { glyph: "󰑙"; size: 48; anchors.verticalCenter: parent.verticalCenter; onClicked: fs.reset() }
        FocusButton {
            glyph: fs.running ? "󰏤" : "󰐊"; primary: true; size: 68; fontSize: 26
            anchors.verticalCenter: parent.verticalCenter
            onClicked: fs.toggle()
        }
        FocusButton {
            glyph: fs.flow && fs.isFocus ? "󰓛" : "󰒭"; size: 48
            anchors.verticalCenter: parent.verticalCenter
            onClicked: fs.skip()
        }
    }

    // ---- lengths + label -------------------------------------------------------------
    Row {
        id: lengths
        anchors.top: controls.bottom
        anchors.topMargin: 18
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 22
        opacity: !page.custom ? 0 : (fs.running ? 0.35 : 1)
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.panel(200) } }

        Repeater {
            model: fs.flow ? [] : [
                { key: "focus", title: "Focus",       step: 5 },
                { key: "short", title: "Short break", step: 1 },
                { key: "long",  title: "Long break",  step: 5 }
            ]
            delegate: Row {
                required property var modelData
                spacing: 8
                anchors.verticalCenter: parent.verticalCenter
                FocusButton { glyph: "󰍴"; size: 26; fontSize: 12; enabled: !fs.running; anchors.verticalCenter: parent.verticalCenter; onClicked: fs.adjust(modelData.key, -modelData.step) }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (modelData.key === "focus" ? fs.focusMin : (modelData.key === "short" ? fs.shortMin : fs.longMin)) + " min"
                        color: Look.ink; font.family: Appearance.font; font.pixelSize: 14
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Look.micro(modelData.title)
                        color: Look.inkFaint; font.family: Appearance.font
                        font.pixelSize: 10; font.letterSpacing: Look.microSpacing
                    }
                }
                FocusButton { glyph: "󰐕"; size: 26; fontSize: 12; enabled: !fs.running; anchors.verticalCenter: parent.verticalCenter; onClicked: fs.adjust(modelData.key, modelData.step) }
            }
        }
        Text {
            visible: fs.flow
            width: 420; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: "Flow counts up. Press stop when you are done; a break of about " + Math.max(5, Math.round(fs.elapsed / 60 / 5)) + " min follows."
            color: Look.inkDim; font.family: Appearance.font; font.pixelSize: 12
        }
    }

    Item {
        id: labelBox
        anchors.top: lengths.bottom
        anchors.topMargin: 18
        anchors.horizontalCenter: parent.horizontalCenter
        width: 360; height: 40
        opacity: page.custom ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.panel(260) } }
        Rectangle { anchors.fill: parent; radius: height / 2; color: Look.tonal }
        TextInput {
            id: labelInput
            anchors.fill: parent
            anchors.leftMargin: 20; anchors.rightMargin: 20
            verticalAlignment: TextInput.AlignVCenter
            color: Look.ink; font.family: Appearance.font; font.pixelSize: 13
            clip: true
            text: fs.label
            onTextChanged: fs.label = text
            Text {
                visible: labelInput.text === ""
                anchors.verticalCenter: parent.verticalCenter
                text: "What are you studying? (saved with the session)"
                color: Look.inkFaint; font: labelInput.font
            }
        }
    }
}
