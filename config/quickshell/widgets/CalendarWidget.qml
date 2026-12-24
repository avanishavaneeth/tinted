// CalendarWidget.qml - a month calendar.
//
//   Hover       days swell toward the pointer like a dock; the neighbours lean in
//   Tap a day   it gets a ring (tap again to drop it)
//   < >         (or scroll) flip months - the grid slides away and the days pop back in a wave
//   Tap title   fly back to today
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

Item {
    id: w
    property var host: null

    SystemClock { id: clk; precision: SystemClock.Minutes }

    readonly property date now: clk.date
    readonly property int todayY: now.getFullYear()
    readonly property int todayM: now.getMonth()
    readonly property int today: now.getDate()

    // month being shown (offset from the current one)
    property int offset: 0
    readonly property date viewDate: new Date(todayY, todayM + offset, 1)
    readonly property int year: viewDate.getFullYear()
    readonly property int month: viewDate.getMonth()
    readonly property bool atToday: offset === 0
    property int selected: 0
    property int waveTick: 0
    property real slideDir: 1

    readonly property var cells: {
        var lead = (new Date(year, month, 1).getDay() + 6) % 7     // Monday first
        var days = new Date(year, month + 1, 0).getDate()
        var out = []
        for (var i = 0; i < 42; i++) {
            var d = i - lead + 1
            out.push(d >= 1 && d <= days ? d : 0)
        }
        return out
    }

    readonly property real pad: 18
    readonly property real cellW: (width - pad * 2) / 7
    readonly property real cellH: Math.min(cellW, (height - pad * 2 - 40) / 7)

    // ---- month change: slide the grid out, swap, spring the days back in ---------------------
    property int pendingOffset: 0
    SequentialAnimation {
        id: flip
        ParallelAnimation {
            NumberAnimation { target: gridBox; property: "x"; to: -w.slideDir * 46; duration: Motion.widget(150)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
            NumberAnimation { target: gridBox; property: "opacity"; to: 0; duration: Motion.widget(150) }
        }
        ScriptAction {
            script: {
                w.offset = w.pendingOffset
                w.selected = 0
                w.waveTick++
                gridBox.x = w.slideDir * 46
            }
        }
        ParallelAnimation {
            NumberAnimation { target: gridBox; property: "x"; to: 0; duration: Motion.widget(520)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
            NumberAnimation { target: gridBox; property: "opacity"; to: 1; duration: Motion.widget(200) }
        }
    }
    function goto(off) {
        if (off === offset || flip.running) return
        slideDir = off > offset ? 1 : -1
        pendingOffset = off
        flip.start()
    }

    // ---- header -------------------------------------------------------------------------------
    Item {
        id: header
        x: w.pad; y: w.pad - 6
        width: parent.width - w.pad * 2; height: 30

        Text {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatDateTime(w.viewDate, "MMMM yyyy")
            font.family: M3.font; font.pixelSize: 16; font.weight: Font.Medium
            color: titleArea.containsMouse ? M3.primary : M3.surfaceText
            Behavior on color { ColorAnimation { duration: Motion.widget(150) } }
            MouseArea {
                id: titleArea
                anchors { fill: parent; margins: -4 }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: m => {
                    if (w.offset !== 0) w.goto(0)
                }
            }
        }

        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 6
            Repeater {
                model: [ { g: "\uf053", d: -1 }, { g: "\uf054", d: 1 } ]
                Rectangle {
                    id: nav
                    required property var modelData
                    width: 26; height: 26; radius: Theme.r(13)
                    color: navArea.pressed ? M3.primary : (navArea.containsMouse ? M3.primaryContainer : "transparent")
                    scale: navArea.pressed ? 0.8 : (navArea.containsMouse ? 1.18 : 1)
                    Behavior on scale { NumberAnimation { duration: Motion.widget(260)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                    Behavior on color { ColorAnimation { duration: Motion.widget(140) } }
                    Text {
                        anchors.centerIn: parent
                        text: nav.modelData.g
                        font.family: M3.font; font.pixelSize: 11
                        color: navArea.pressed ? M3.primaryText : M3.surfaceText
                        x: navArea.containsMouse ? nav.modelData.d * 1.5 : 0
                        Behavior on x { NumberAnimation { duration: Motion.widget(200)
                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                    }
                    MouseArea {
                        id: navArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: m => {
                            w.goto(w.offset + nav.modelData.d)
                        }
                    }
                }
            }
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: e => w.goto(w.offset + (e.angleDelta.y > 0 ? -1 : 1))
    }

    // ---- weekday row + day grid -----------------------------------------------------------------
    Row {
        x: w.pad; y: w.pad + 30
        Repeater {
            model: ["M", "T", "W", "T", "F", "S", "S"]
            Text {
                required property string modelData
                required property int index
                width: w.cellW; height: w.cellH
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: modelData
                font.family: M3.font; font.pixelSize: 11
                color: M3.surfaceVariantText
                scale: 1 + 0.35 * grid.hotv * Math.exp(-Math.pow((grid.mx - (index + 0.5) * w.cellW) / (w.cellW * 1.2), 2))
                Behavior on scale { NumberAnimation { duration: Motion.widget(140) } }
            }
        }
    }

    Item {
        id: gridBox
        x: 0; y: w.pad + 30 + w.cellH
        width: parent.width; height: w.cellH * 6

        Item {
            id: grid
            x: w.pad
            width: w.cellW * 7; height: w.cellH * 6
            property real mx: -1000
            property real my: -1000
            property bool hot: false
            property real hotv: hot ? 1 : 0
            Behavior on hotv { NumberAnimation { duration: Motion.widget(220) } }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: m => { grid.mx = m.x; grid.my = m.y }
                onEntered: grid.hot = true
                onExited: grid.hot = false
            }

            Repeater {
                model: w.cells
                Item {
                    id: cell
                    required property int modelData
                    required property int index
                    readonly property int col: index % 7
                    readonly property int row: Math.floor(index / 7)
                    readonly property real ccx: (col + 0.5) * w.cellW
                    readonly property real ccy: (row + 0.5) * w.cellH
                    readonly property real dist: Math.sqrt((ccx - grid.mx) * (ccx - grid.mx) + (ccy - grid.my) * (ccy - grid.my))
                    readonly property real mag: 1 + 0.75 * grid.hotv * Math.exp(-Math.pow(dist / (w.cellW * 1.15), 2))
                    readonly property bool isToday: modelData === w.today && w.atToday
                    readonly property bool isSel: modelData > 0 && modelData === w.selected
                    property real pop: 1

                    x: col * w.cellW; y: row * w.cellH
                    width: w.cellW; height: w.cellH
                    z: mag > 1.15 ? 2 : 0
                    scale: mag * pop
                    // lean away from the pointer so the swell has room
                    transform: Translate {
                        x: (cell.ccx - grid.mx) / Math.max(12, cell.dist) * (cell.mag - 1) * 7 * (cell.dist > 1 ? 1 : 0)
                        y: (cell.ccy - grid.my) / Math.max(12, cell.dist) * (cell.mag - 1) * 7 * (cell.dist > 1 ? 1 : 0)
                    }

                    // wave-in after a month change
                    SequentialAnimation {
                        id: popIn
                        PropertyAction { target: cell; property: "pop"; value: 0.2 }
                        PauseAnimation { duration: Motion.widget((cell.col + cell.row) * 34) }
                        NumberAnimation { target: cell; property: "pop"; to: 1; duration: Motion.widget(520)
                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                    }
                    Connections {
                        target: w
                        function onWaveTickChanged() { popIn.restart() }
                    }

                    // today marker (+ a ripple ring that breathes out)
                    Rectangle {
                        id: todayDot
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 2
                        height: width; radius: width / 2
                        color: M3.primary
                        visible: cell.isToday
                    }
                    // selected ring, springs in
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 2
                        height: width; radius: width / 2
                        color: "transparent"
                        border.width: Preferences.bw(2); border.color: M3.primary
                        visible: opacity > 0.01 && !cell.isToday
                        opacity: cell.isSel ? 1 : 0
                        scale: cell.isSel ? 1 : 0.3
                        Behavior on opacity { NumberAnimation { duration: Motion.widget(140) } }
                        Behavior on scale { NumberAnimation { duration: Motion.widget(420)
                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: modelData > 0
                        text: modelData
                        font.family: M3.font; font.pixelSize: 12
                        font.weight: cell.isToday || cell.isSel ? Font.Bold : Font.Normal
                        color: cell.isToday ? M3.primaryText
                             : (cell.isSel || cell.mag > 1.3) ? M3.primary : M3.surfaceText
                        Behavior on color { ColorAnimation { duration: Motion.widget(120) } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: cell.modelData > 0
                        cursorShape: Qt.PointingHandCursor
                        onPressed: m => {
                            w.selected = cell.isSel ? 0 : cell.modelData
                            popIn.stop(); cell.pop = 1
                            bounce.restart()
                        }
                    }
                    SequentialAnimation {
                        id: bounce
                        NumberAnimation { target: cell; property: "pop"; to: 0.94; duration: Motion.widget(70) }
                        NumberAnimation { target: cell; property: "pop"; to: 1; duration: Motion.widget(520)
                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                    }
                }
            }
        }
    }
}
