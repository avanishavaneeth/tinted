// FocusWidget.qml - compact Pomodoro / focus timer card for the desktop.
// Sits on top of FocusState (the same engine the Focus hub uses), so starting
// here starts the real timer and the hub stays in sync.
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
    id: w
    property var host: null

    readonly property var fs: FocusState
    readonly property real p: fs.untouched ? 0 : fs.progress
    readonly property color ringColor: fs.isFocus ? Look.accent : Theme.alpha(Look.ink, 0.72)

    Column {
        anchors.centerIn: parent
        spacing: 10
        width: parent.width - 24

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Look.micro(fs.phaseLabel)
            color: fs.isFocus ? Look.accent : Look.inkDim
            font.family: Appearance.font
            font.pixelSize: Look.microSize
            font.letterSpacing: Look.microSpacing
        }

        Item {
            width: 140; height: 140
            anchors.horizontalCenter: parent.horizontalCenter

            Canvas {
                id: ring
                anchors.fill: parent
                property real prog: w.p
                property color track: Look.tonal
                property color fill: w.ringColor
                onProgChanged: requestPaint()
                onTrackChanged: requestPaint()
                onFillChanged: requestPaint()
                Component.onCompleted: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const cx = width / 2, cy = height / 2, r = width / 2 - 8, lw = 10
                    ctx.lineWidth = lw; ctx.lineCap = "round"
                    ctx.strokeStyle = track.toString()
                    ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.stroke()
                    const a0 = -Math.PI / 2
                    const a1 = a0 + Math.PI * 2 * Math.max(0, Math.min(1, prog))
                    ctx.strokeStyle = fill.toString()
                    ctx.beginPath(); ctx.arc(cx, cy, r, a0, a1, false); ctx.stroke()
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: fs.display
                    color: Look.ink
                    font.family: Appearance.font
                    font.pixelSize: 28
                    font.weight: Font.Light
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: fs.preset
                    color: Look.inkFaint
                    font.family: Appearance.font
                    font.pixelSize: 11
                }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            FocusButton { glyph: "󰑙"; size: 34; onClicked: fs.reset() }
            FocusButton { glyph: fs.running ? "󰏤" : "󰐊"; primary: true; size: 44; fontSize: 18; onClicked: fs.toggle() }
            FocusButton { glyph: fs.flow && fs.isFocus ? "󰓛" : "󰒭"; size: 34; onClicked: fs.skip() }
        }
    }
}
