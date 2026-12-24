// ClockWidget.qml - desktop clock with 17 faces.
//
//   Tap            next face
//   Scroll         next / previous face
//   Right-click    12 / 24 hour
//   Hover          dots and dot digits swell toward the pointer, numerals drift toward it
//
//   Dot grid / dark faces (they keep their dark tile or disc):
//     0 Dot digital   1 Red analog   2 Minimal analog   3 Dot ring   4 Hybrid
//     12 Orbit        13 Binary      15 Dot stack
//   Material face (tonal disc):
//     11 Material analog
//   Numerals only - no background, the digits float on the wallpaper:
//     5 Stack   6 Thin   7 Roll   8 Outline   9 Seconds
//     10 Numerals (analog)   14 Date   16 Grid
//
// The face is stored per widget (the "variant" in desktop-widgets.json).
import Quickshell
import Quickshell.Io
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
    id: w

    // Set by DesktopWidgets: the card this widget lives in, and the stored face.
    property var host: null
    property int variant: 0
    signal variantEdited(int v)

    readonly property int styleCount: 17
    readonly property int style: ((variant % styleCount) + styleCount) % styleCount

    // faces drawn on a round dial / with no background at all
    readonly property bool analog: [1, 2, 3, 10, 11, 12].indexOf(style) >= 0
    readonly property bool bare:   [5, 6, 7, 8, 9, 10, 14, 16].indexOf(style) >= 0
    // only the sweeping-hand faces need millisecond updates
    readonly property bool sweepHand: style === 10 || style === 11

    SystemClock {
        id: clk
        precision: w.sweepHand ? SystemClock.Milliseconds : SystemClock.Seconds
    }

    readonly property bool use24h: Preferences.clock24h

    readonly property real hours:   (clk.hours % 12) + clk.minutes / 60.0 + clk.seconds / 3600.0
    readonly property real minutes: clk.minutes + clk.seconds / 60.0
    readonly property real seconds: clk.seconds + clk.milliseconds / 1000.0
    readonly property int secInt: clk.seconds

    // Hour text comes from Preferences (ClockFormat.js): Qt's "hh" is 24-hour without "AP".
    readonly property string hh: Preferences.hours(clk.date)
    readonly property string hNum: Preferences.hourNumber(clk.date)
    readonly property string mm: Qt.formatDateTime(clk.date, "mm")
    readonly property string ss: Qt.formatDateTime(clk.date, "ss")
    readonly property string ap: (clk.hours >= 12 ? "PM" : "AM")
    readonly property string numFont: NothingStyle.numFont

    // ---- face swap: fade + shrink out, swap, grow back in -----------------------------------------
    property int nextStyle: 0
    SequentialAnimation {
        id: swap
        ParallelAnimation {
            NumberAnimation { target: stage; property: "scale"; to: 0.9; duration: Motion.widget(120)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
            NumberAnimation { target: stage; property: "opacity"; to: 0; duration: Motion.widget(120) }
        }
        ScriptAction {
            script: {
                w.variant = w.nextStyle
                w.variantEdited(w.variant)
            }
        }
        ParallelAnimation {
            NumberAnimation { target: stage; property: "scale"; to: 1; duration: Motion.widget(320)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: stage; property: "opacity"; to: 1; duration: Motion.widget(200) }
        }
    }
    function cycle(dir) {
        if (swap.running) return
        nextStyle = ((style + (dir || 1)) % styleCount + styleCount) % styleCount
        swap.start()
    }
    function toggle24() {
        Preferences.setClock24h(!Preferences.clock24h)
    }

    // ---- input ----------------------------------------------------------------------------------
    property real mx: -1000
    property real my: -1000
    property bool hot: false
    property real hotv: hot ? 1 : 0
    Behavior on hotv { NumberAnimation { duration: Motion.widget(220) } }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: m => { w.mx = m.x; w.my = m.y }
        onEntered: w.hot = true
        onExited: { w.hot = false; w.mx = -1000; w.my = -1000 }
        onPressed: m => {
            if (m.button === Qt.RightButton) w.toggle24()
            else w.cycle(1)
        }
        onWheel: wh => w.cycle(wh.angleDelta.y > 0 ? -1 : 1)
    }

    // ---- a numeral (plain text, no hopping) ---------------------------------------------------------
    component Num: Text {
        font.family: NothingStyle.numFont
        renderType: Text.QtRendering
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    // ---- a rolling odometer digit ------------------------------------------------------------
    component RollDigit: Item {
        id: rd
        property real size: 60
        property string ch: "0"
        property color color: NothingStyle.white
        property int weight: Font.Bold
        property string shown: ch
        property string old: ch
        property real t: 1
        width: size * 0.62; height: size * 1.08
        clip: true
        onChChanged: { old = shown; shown = ch; roll.restart() }
        NumberAnimation { id: roll; target: rd; property: "t"; from: 0; to: 1; duration: Motion.widget(520)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        Text {
            width: rd.width; height: rd.height
            y: -rd.t * rd.height
            opacity: Math.max(0, 1 - rd.t * 1.6)
            text: rd.old
            font.family: NothingStyle.numFont; font.pixelSize: rd.size; font.weight: rd.weight
            color: rd.color
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
        Text {
            width: rd.width; height: rd.height
            y: (1 - rd.t) * rd.height
            text: rd.shown
            font.family: NothingStyle.numFont; font.pixelSize: rd.size; font.weight: rd.weight
            color: rd.color
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
    }

    // ---- an analog hand, pivoting on (ox, oy) ----------------------------------------------------
    component Hand: Item {
        id: hd
        property real ox: 0
        property real oy: 0
        property real angle: 0
        property real len: 40
        property real thick: 4
        property real tail: 0
        property color color: "white"
        x: ox; y: oy; width: 0; height: 0
        rotation: angle
        Rectangle {
            width: hd.thick; height: hd.len + hd.tail
            radius: width / 2
            color: hd.color
            x: -width / 2; y: -hd.len
            antialiasing: true
        }
    }

    // ---- shared geometry ---------------------------------------------------------------------------
    readonly property real faceSize: Math.min(width, height)
    readonly property real cx: width / 2
    readonly property real cy: height / 2

    // Everything the clock draws lives on the stage so a face change can fade it as one piece.
    // Faces with no background get a soft shadow so the digits stay readable on any wallpaper.
    Item {
        id: stage
        anchors.fill: parent
        transformOrigin: Item.Center
        // hover: the whole face leans a few pixels toward the pointer and swells slightly
        property real pull: w.bare ? w.hotv : 0
        transform: Translate {
            x: stage.pull * (w.mx - w.cx) * 0.035
            y: stage.pull * (w.my - w.cy) * 0.035
        }
        layer.enabled: w.bare
        layer.smooth: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "#000000"
            shadowOpacity: Surface.shadowOpacity * 0.65
            shadowBlur: BarSettings.shadowSize
            shadowVerticalOffset: BarSettings.shadowLength * 0.25
            shadowHorizontalOffset: 0
        }

        // ========================================================================================
        // Round dial (1, 2, 3, 11, 12). Numerals analog (10) has none.
        // ========================================================================================
        Rectangle {
            id: face
            visible: w.analog && !w.bare
            width: w.faceSize; height: w.faceSize
            x: w.cx - width / 2; y: w.cy - height / 2
            radius: width / 2
            color: w.style === 11 ? M3.primaryContainer : NothingStyle.black
            antialiasing: true
        }

        // Face 1: progress ring (seconds)
        Canvas {
            id: ring
            visible: w.style === 1
            anchors.fill: face
            antialiasing: true
            property real sec: w.secInt
            onSecChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                var c = width / 2, r = width * 0.455
                ctx.lineWidth = width * 0.035
                ctx.lineCap = "round"
                ctx.strokeStyle = NothingStyle.line
                ctx.beginPath(); ctx.arc(c, c, r, 0, Math.PI * 2); ctx.stroke()
                var frac = (sec + 1) / 60
                ctx.strokeStyle = NothingStyle.red
                ctx.beginPath()
                ctx.arc(c, c, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * frac)
                ctx.stroke()
            }
            Component.onCompleted: requestPaint()
        }

        // Face 3: ring of 60 dots, accent up to the current second
        Repeater {
            model: w.style === 3 ? 60 : 0
            Rectangle {
                required property int index
                readonly property real fs: w.faceSize
                readonly property real bx: w.cx + Math.sin(index * Math.PI / 30) * fs * 0.43
                readonly property real by: w.cy - Math.cos(index * Math.PI / 30) * fs * 0.43
                readonly property real dd: Math.sqrt((bx - w.mx) * (bx - w.mx) + (by - w.my) * (by - w.my)) / fs
                width: index % 5 === 0 ? fs * 0.034 : fs * 0.02
                height: width; radius: width / 2
                x: bx - width / 2
                y: by - height / 2
                scale: 1 + 1.6 * w.hotv * Math.exp(-dd * dd * 70)
                color: index <= w.secInt ? NothingStyle.red
                     : index % 5 === 0 ? NothingStyle.white : NothingStyle.line
            }
        }
        DotDigits {
            id: ringDigits
            visible: w.style === 3
            anchors.centerIn: face
            text: Preferences.hours(clk.date) + ":" + Preferences.minutes(clk.date)
            pitch: Math.max(2, w.faceSize * 0.5 / 25)
            hot: w.hotv
            px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
        }

        // Faces 1 and 2: 12 dot ticks that swell toward the pointer like a dock
        Repeater {
            model: (w.style === 1 || w.style === 2) ? 12 : 0
            Rectangle {
                required property int index
                readonly property real fs: w.faceSize
                readonly property real rad: fs * (w.style === 1 ? 0.35 : 0.40)
                readonly property real bx: w.cx + Math.sin(index * Math.PI / 6) * rad
                readonly property real by: w.cy - Math.cos(index * Math.PI / 6) * rad
                readonly property real dd: Math.sqrt((bx - w.mx) * (bx - w.mx) + (by - w.my) * (by - w.my)) / fs
                width: index % 3 === 0 ? fs * 0.045 : fs * 0.025
                height: width; radius: width / 2
                x: bx - width / 2
                y: by - height / 2
                scale: 1 + 1.8 * w.hotv * Math.exp(-dd * dd * 38)
                color: index === 0 ? NothingStyle.red
                     : index % 3 === 0 ? NothingStyle.white : NothingStyle.dim
            }
        }

        // Faces 1 and 2: hands
        Hand {
            visible: w.style === 1 || w.style === 2
            ox: w.cx; oy: w.cy
            angle: w.hours * 30
            len: w.faceSize * 0.22 - 3; thick: Math.max(6, w.faceSize * 0.055)
            color: NothingStyle.white
        }
        Hand {
            visible: w.style === 1 || w.style === 2
            ox: w.cx; oy: w.cy
            angle: w.minutes * 6
            len: w.faceSize * 0.31 - 3; thick: Math.max(4, w.faceSize * 0.04)
            color: w.style === 2 ? NothingStyle.red : NothingStyle.white
        }
        Rectangle {
            visible: w.style === 1 || w.style === 2
            width: Math.max(10, w.faceSize * 0.075); height: width; radius: width / 2
            x: w.cx - width / 2; y: w.cy - height / 2
            color: NothingStyle.red
            scale: 1 + w.hotv * 0.12
        }

        // ========================================================================================
        // Face 10: Numerals - 1..12 floating on the wallpaper, hands, no dial
        // ========================================================================================
        Repeater {
            model: w.style === 10 ? 12 : 0
            Text {
                required property int index
                readonly property real ang: (index + 1) * Math.PI / 6
                text: index + 1
                x: w.cx + Math.sin(ang) * w.faceSize * 0.385 - width / 2
                y: w.cy - Math.cos(ang) * w.faceSize * 0.385 - height / 2
                font.family: w.numFont
                font.pixelSize: w.faceSize * ((index + 1) % 3 === 0 ? 0.13 : 0.10)
                font.weight: (index + 1) % 3 === 0 ? Font.Bold : Font.Medium
                color: index === 11 ? NothingStyle.red
                     : (index + 1) % 3 === 0 ? NothingStyle.white : NothingStyle.dim
                renderType: Text.QtRendering
            }
        }
        Hand {
            visible: w.style === 10
            ox: w.cx; oy: w.cy
            angle: w.hours * 30
            len: w.faceSize * 0.22; thick: Math.max(6, w.faceSize * 0.05)
            color: NothingStyle.white
        }
        Hand {
            visible: w.style === 10
            ox: w.cx; oy: w.cy
            angle: w.minutes * 6
            len: w.faceSize * 0.31; thick: Math.max(4, w.faceSize * 0.034)
            color: NothingStyle.white
        }
        Hand {
            visible: w.style === 10
            ox: w.cx; oy: w.cy
            angle: w.seconds * 6
            len: w.faceSize * 0.34; thick: Math.max(2, w.faceSize * 0.012)
            tail: w.faceSize * 0.06
            color: NothingStyle.red
        }
        Rectangle {
            visible: w.style === 10
            width: Math.max(10, w.faceSize * 0.06); height: width; radius: width / 2
            x: w.cx - width / 2; y: w.cy - height / 2
            color: NothingStyle.red
        }

        // ========================================================================================
        // Face 11: Material analog - tonal disc, pill hands
        // ========================================================================================
        Repeater {
            model: w.style === 11 ? 12 : 0
            Item {
                required property int index
                x: w.cx; y: w.cy; width: 0; height: 0
                rotation: index * 30
                Rectangle {
                    width: Math.max(3, w.faceSize * (index % 3 === 0 ? 0.03 : 0.018))
                    height: w.faceSize * (index % 3 === 0 ? 0.08 : 0.04)
                    radius: width / 2
                    x: -width / 2; y: -w.faceSize * 0.43
                    color: index % 3 === 0 ? M3.primaryContainerText : NothingStyle.a(M3.primaryContainerText, 0.5)
                    antialiasing: true
                }
            }
        }
        Hand {
            visible: w.style === 11
            ox: w.cx; oy: w.cy
            angle: w.hours * 30
            len: w.faceSize * 0.2; thick: Math.max(8, w.faceSize * 0.07)
            color: M3.primaryContainerText
        }
        Hand {
            visible: w.style === 11
            ox: w.cx; oy: w.cy
            angle: w.minutes * 6
            len: w.faceSize * 0.31; thick: Math.max(6, w.faceSize * 0.052)
            color: M3.primary
        }
        Hand {
            visible: w.style === 11
            ox: w.cx; oy: w.cy
            angle: w.seconds * 6
            len: w.faceSize * 0.33; thick: Math.max(2, w.faceSize * 0.014)
            tail: w.faceSize * 0.05
            color: M3.error
        }
        Rectangle {
            visible: w.style === 11
            width: Math.max(12, w.faceSize * 0.075); height: width; radius: width / 2
            x: w.cx - width / 2; y: w.cy - height / 2
            color: M3.primaryContainerText
            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.4; height: width; radius: width / 2
                color: M3.primaryContainer
            }
        }

        // ========================================================================================
        // Face 12: Orbit - three dot rings: hours (inner), minutes (middle), seconds (outer)
        // ========================================================================================
        Repeater {
            model: w.style === 12 ? 132 : 0
            Rectangle {
                required property int index
                readonly property int ring: index < 12 ? 0 : (index < 72 ? 1 : 2)
                readonly property int n: ring === 0 ? 12 : 60
                readonly property int k: ring === 0 ? index : (ring === 1 ? index - 12 : index - 72)
                readonly property real fs: w.faceSize
                readonly property real rad: fs * (ring === 0 ? 0.17 : (ring === 1 ? 0.29 : 0.41))
                readonly property real ang: k / n * Math.PI * 2
                readonly property int cur: ring === 0 ? (clk.hours % 12) : (ring === 1 ? clk.minutes : w.secInt)
                readonly property bool now: k === cur
                readonly property real bx: w.cx + Math.sin(ang) * rad
                readonly property real by: w.cy - Math.cos(ang) * rad
                readonly property real dd: Math.sqrt((bx - w.mx) * (bx - w.mx) + (by - w.my) * (by - w.my)) / fs
                width: now ? fs * (ring === 0 ? 0.075 : 0.05)
                     : (k % (ring === 0 ? 3 : 5) === 0 ? fs * 0.026 : fs * 0.016)
                height: width; radius: width / 2
                x: bx - width / 2; y: by - height / 2
                scale: 1 + 1.2 * w.hotv * Math.exp(-dd * dd * 50)
                color: now ? (ring === 0 ? NothingStyle.red : (ring === 1 ? NothingStyle.white : NothingStyle.red))
                     : (k < cur ? NothingStyle.a(NothingStyle.white, 0.5) : NothingStyle.a(NothingStyle.white, 0.14))
                Behavior on color { ColorAnimation { duration: Motion.widget(200) } }
            }
        }
        Num {
            visible: w.style === 12
            x: w.cx - width / 2; y: w.cy - height / 2
            width: w.faceSize * 0.3; height: w.faceSize * 0.14
            text: w.hNum + ":" + w.mm
            color: NothingStyle.white
            font.pixelSize: 200; fontSizeMode: Text.Fit; minimumPixelSize: 8
            font.weight: Font.DemiBold
        }

        // ========================================================================================
        // Tiles with a dark background (0, 4, 13, 15)
        // ========================================================================================
        Rectangle {
            visible: !w.analog && !w.bare
            anchors.fill: parent
            radius: NothingStyle.corner
            color: NothingStyle.black
            antialiasing: true
        }

        // Face 0: big dot digits + date
        Item {
            visible: w.style === 0
            anchors.fill: parent
            DotDigits {
                id: big
                anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter
                          verticalCenterOffset: -parent.height * 0.08 }
                text: Preferences.hours(clk.date) + ":" + Preferences.minutes(clk.date)
                pitch: Math.max(2, Math.min(w.width * 0.82 / 25, w.height * 0.42 / 7))
                hot: w.hotv
                px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
            }
            Text {
                anchors { horizontalCenter: parent.horizontalCenter; top: big.bottom; topMargin: big.pitch * 2 }
                text: Qt.formatDateTime(clk.date, "ddd, d MMM").toUpperCase()
                font.family: NothingStyle.font
                font.pixelSize: Math.max(11, big.pitch * 2.4)
                font.letterSpacing: 1.5
                color: NothingStyle.red
            }
        }

        // Face 4: centred dot-matrix time. Single dot = 12/24 indicator.
        Item {
            visible: w.style === 4
            anchors.fill: parent
            DotDigits {
                id: hy
                anchors.centerIn: parent
                pitch: Math.max(2, Math.min(w.width * 0.82 / 25, w.height * 0.48 / 7))
                text: Preferences.hours(clk.date) + ":" + Preferences.minutes(clk.date)
                hot: w.hotv
                px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
            }
            Rectangle {
                anchors { horizontalCenter: parent.horizontalCenter; top: hy.bottom
                          topMargin: Math.max(6, hy.pitch * 1.1) + hy.pitch * 0.55 }
                width: Math.max(10, hy.pitch * 1.2); height: width; radius: width / 2
                color: w.use24h ? NothingStyle.red : NothingStyle.a(NothingStyle.white, 0.18)
                Behavior on color { ColorAnimation { duration: Motion.widget(260) } }
            }
        }

        // Face 13: Binary - every digit as a column of dots (8 4 2 1), seconds in the accent
        Item {
            id: binBox
            visible: w.style === 13
            anchors.fill: parent
            readonly property var digits: [w.hh[0], w.hh[1], w.mm[0], w.mm[1], w.ss[0], w.ss[1]]
            readonly property var bitsShown: [2, 4, 3, 4, 3, 4]
            readonly property real cell: Math.min(w.width * 0.84 / 6, w.height * 0.56 / 4)
            Item {
                id: binGrid
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -parent.height * 0.06
                width: binBox.cell * 6; height: binBox.cell * 4
                Repeater {
                    model: binBox.visible ? 24 : 0
                    Item {
                        required property int index
                        readonly property int col: Math.floor(index / 4)
                        readonly property int row: index % 4
                        readonly property bool shown: row >= 4 - binBox.bitsShown[col]
                        readonly property bool on: (parseInt(binBox.digits[col]) >> (3 - row)) & 1
                        x: col * binBox.cell; y: row * binBox.cell
                        width: binBox.cell; height: binBox.cell
                        Rectangle {
                            visible: parent.shown
                            anchors.centerIn: parent
                            width: binBox.cell * 0.62; height: width; radius: width / 2
                            color: parent.on ? (parent.col >= 4 ? NothingStyle.red : NothingStyle.white)
                                             : NothingStyle.a(NothingStyle.white, 0.10)
                            scale: parent.on ? 1 : 0.7
                            Behavior on color { ColorAnimation { duration: Motion.widget(240) } }
                            Behavior on scale { NumberAnimation { duration: Motion.widget(240)
                                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        }
                    }
                }
            }
            Text {
                anchors { horizontalCenter: parent.horizontalCenter; top: binGrid.bottom; topMargin: binBox.cell * 0.35 }
                text: w.hh + ":" + w.mm + ":" + w.ss
                font.family: NothingStyle.font
                font.pixelSize: Math.max(10, binBox.cell * 0.4)
                font.letterSpacing: 1.5
                color: NothingStyle.dim
            }
        }

        // Face 15: Dot stack - hours over minutes, in dots
        Item {
            visible: w.style === 15
            anchors.fill: parent
            readonly property real p: Math.max(2, Math.min(w.width * 0.7 / 11, w.height * 0.36 / 7))
            Column {
                anchors.centerIn: parent
                spacing: parent.p * 2
                DotDigits {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: w.hh
                    pitch: parent.parent.p
                    hot: w.hotv
                    px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
                }
                DotDigits {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: w.mm
                    pitch: parent.parent.p
                    onColor: NothingStyle.red
                    hot: w.hotv
                    px: mapFromItem(w, w.mx, w.my).x; py: mapFromItem(w, w.mx, w.my).y
                }
            }
        }

        // ========================================================================================
        // Numerals only, no background (5-9, 15, 17)
        // ========================================================================================

        // Face 5 - Stack: hour over minute, heavy and round, the minute in the accent.
        Item {
            visible: w.style === 5
            anchors.fill: parent
            Column {
                anchors.centerIn: parent
                spacing: -w.height * 0.07
                Num {
                    width: w.width; height: w.height * 0.46
                    text: w.hNum
                    color: NothingStyle.white
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Black
                }
                Num {
                    width: w.width; height: w.height * 0.46
                    text: w.mm
                    color: NothingStyle.red
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Black
                }
            }
        }

        // Face 6 - Thin: one ultralight line, colon breathing.
        Item {
            visible: w.style === 6
            anchors.fill: parent
            Row {
                anchors.centerIn: parent
                spacing: 0
                Num {
                    height: w.height * 0.6; width: w.width * 0.40
                    text: w.hNum; color: NothingStyle.white
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Thin
                    horizontalAlignment: Text.AlignRight
                }
                Num {
                    height: w.height * 0.6; width: w.width * 0.08
                    text: ":"; color: NothingStyle.red
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Light
                    opacity: w.secInt % 2 === 0 ? 1 : 0.25
                    Behavior on opacity { NumberAnimation { duration: Motion.widget(380) } }
                }
                Num {
                    height: w.height * 0.6; width: w.width * 0.40
                    text: w.mm; color: NothingStyle.white
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Thin
                    horizontalAlignment: Text.AlignLeft
                }
            }
        }

        // Face 7 - Roll: odometer digits that tumble over when they change.
        Item {
            id: rollBox
            visible: w.style === 7
            anchors.fill: parent
            readonly property real sz: Math.min(w.width * 0.92 / 2.9, w.height * 0.6)
            Row {
                anchors.centerIn: parent
                spacing: 0
                RollDigit { size: rollBox.sz; ch: w.hh[0]; visible: w.use24h || w.hh[0] !== "0" }
                RollDigit { size: rollBox.sz; ch: w.hh[1] }
                Item {
                    width: rollBox.sz * 0.3; height: rollBox.sz * 1.08
                    Column {
                        anchors.centerIn: parent
                        spacing: rollBox.sz * 0.2
                        Repeater {
                            model: 2
                            Rectangle {
                                width: rollBox.sz * 0.12; height: width; radius: width / 2
                                color: NothingStyle.red
                                scale: w.secInt % 2 === 0 ? 1 : 0.6
                                Behavior on scale { NumberAnimation { duration: Motion.widget(300)
                                    easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            }
                        }
                    }
                }
                RollDigit { size: rollBox.sz; ch: w.mm[0] }
                RollDigit { size: rollBox.sz; ch: w.mm[1] }
            }
        }

        // Face 8 - Outline: hour solid, minute as a hairline outline.
        Canvas {
            id: outl
            visible: w.style === 8
            anchors.fill: parent
            antialiasing: true
            property string hT: w.hNum
            property string mT: w.mm
            property color fillC: NothingStyle.white
            property color lineC: NothingStyle.red
            onHTChanged: requestPaint()
            onMTChanged: requestPaint()
            onFillCChanged: requestPaint()
            onLineCChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                var px = Math.min(height * 0.5, width * 0.5)
                ctx.font = "bold " + Math.round(px) + "px '" + w.numFont + "'"
                ctx.textAlign = "center"
                ctx.textBaseline = "middle"
                ctx.fillStyle = fillC
                ctx.fillText(hT, width / 2, height * 0.30)
                ctx.lineWidth = Math.max(1.5, px * 0.03)
                ctx.lineJoin = "round"
                ctx.strokeStyle = lineC
                ctx.strokeText(mT, width / 2, height * 0.70)
            }
            Component.onCompleted: requestPaint()
        }

        // Face 9 - Seconds: big rolling HH:MM with the seconds ticking over underneath.
        Item {
            id: secBox
            visible: w.style === 9
            anchors.fill: parent
            readonly property real sz: Math.min(w.width * 0.92 / 2.9, w.height * 0.46)
            Column {
                anchors.centerIn: parent
                spacing: secBox.sz * 0.04
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    RollDigit { size: secBox.sz; ch: w.hh[0]; visible: w.use24h || w.hh[0] !== "0" }
                    RollDigit { size: secBox.sz; ch: w.hh[1] }
                    Item {
                        width: secBox.sz * 0.22; height: secBox.sz * 1.08
                        Text {
                            anchors.centerIn: parent
                            text: ":"; color: NothingStyle.dim
                            font.family: w.numFont; font.pixelSize: secBox.sz * 0.9; font.weight: Font.Light
                            opacity: w.secInt % 2 === 0 ? 1 : 0.3
                            Behavior on opacity { NumberAnimation { duration: Motion.widget(380) } }
                        }
                    }
                    RollDigit { size: secBox.sz; ch: w.mm[0] }
                    RollDigit { size: secBox.sz; ch: w.mm[1] }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    RollDigit { size: secBox.sz * 0.52; ch: w.ss[0]; color: NothingStyle.red; weight: Font.DemiBold }
                    RollDigit { size: secBox.sz * 0.52; ch: w.ss[1]; color: NothingStyle.red; weight: Font.DemiBold }
                }
            }
        }

        // Face 14 - Date: weekday, a huge day number, month and time
        Item {
            visible: w.style === 14
            anchors.fill: parent
            Column {
                anchors.centerIn: parent
                spacing: -w.height * 0.02
                Num {
                    width: w.width; height: w.height * 0.14
                    text: Qt.formatDateTime(clk.date, "dddd").toUpperCase()
                    color: NothingStyle.red
                    font.pixelSize: 100; fontSizeMode: Text.Fit; minimumPixelSize: 8
                    font.weight: Font.Bold; font.letterSpacing: 3
                }
                Num {
                    width: w.width; height: w.height * 0.5
                    text: Qt.formatDateTime(clk.date, "d")
                    color: NothingStyle.white
                    font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                    font.weight: Font.Black
                }
                Num {
                    width: w.width; height: w.height * 0.13
                    text: Qt.formatDateTime(clk.date, "MMMM") + "  ·  " + w.hNum + ":" + w.mm
                          + (w.use24h ? "" : " " + w.ap)
                    color: NothingStyle.dim
                    font.pixelSize: 100; fontSizeMode: Text.Fit; minimumPixelSize: 8
                    font.weight: Font.Medium
                }
            }
        }

        // Face 16 - Grid: four big digits in a 2 x 2 grid, hours white, minutes accent
        Item {
            visible: w.style === 16
            anchors.fill: parent
            readonly property real cw: Math.min(w.width, w.height * 1.1) / 2
            readonly property real chh: Math.min(w.height, w.width / 1.1) / 2
            Grid {
                anchors.centerIn: parent
                columns: 2
                Repeater {
                    model: [ w.hh[0], w.hh[1], w.mm[0], w.mm[1] ]
                    Num {
                        required property string modelData
                        required property int index
                        width: parent.parent.cw; height: parent.parent.chh
                        text: modelData
                        color: index < 2 ? NothingStyle.white : NothingStyle.red
                        font.pixelSize: 400; fontSizeMode: Text.Fit; minimumPixelSize: 20
                        font.weight: Font.Black
                    }
                }
            }
        }
    }
}
