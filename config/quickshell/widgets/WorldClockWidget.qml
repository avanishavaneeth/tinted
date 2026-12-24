// WorldClockWidget.qml - local time plus three cities.
//
//   Tap the title   next set of cities (3 sets)
//   Right-click     12 / 24 hour
// Offsets come from the system timezone database (`date`), so daylight saving is right.
import Quickshell
import Quickshell.Io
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
    property int variant: 0                  // which set of cities
    property string src: ""                  // "24" = 24 hour clock
    signal variantEdited(int v)
    signal srcEdited(string s)

    readonly property var sets: [
        [ { n: "London",      z: "Europe/London" },     { n: "New York",    z: "America/New_York" },    { n: "Tokyo",     z: "Asia/Tokyo" } ],
        [ { n: "Dubai",       z: "Asia/Dubai" },        { n: "Singapore",   z: "Asia/Singapore" },      { n: "Sydney",    z: "Australia/Sydney" } ],
        [ { n: "Los Angeles", z: "America/Los_Angeles" }, { n: "Paris",     z: "Europe/Paris" },        { n: "Hong Kong", z: "Asia/Hong_Kong" } ]
    ]
    readonly property var cities: sets[((variant % sets.length) + sets.length) % sets.length]
    // The world clock follows the same saved preference as every other clock.
    // `src` is kept only so old desktop-widgets.json entries stay loadable.
    readonly property bool use24: Preferences.clock24h

    SystemClock { id: clk; precision: SystemClock.Minutes }

    // UTC offsets in minutes for the three cities (filled by `date`)
    property var offs: [0, 0, 0]
    property var buf: []
    readonly property int localOff: -clk.date.getTimezoneOffset()

    function parseOff(s) {
        var m = /^([+-])(\d\d)(\d\d)$/.exec(String(s).trim())
        if (!m) return 0
        return (m[1] === "-" ? -1 : 1) * (parseInt(m[2]) * 60 + parseInt(m[3]))
    }
    function refresh() {
        buf = []
        offProc.running = false
        offProc.command = ["sh", "-c", "for z in \"$@\"; do TZ=$z date +%z; done", "sh",
                           cities[0].z, cities[1].z, cities[2].z]
        offProc.running = true
    }
    Process {
        id: offProc
        stdout: SplitParser {
            onRead: data => {
                w.buf = w.buf.concat([w.parseOff(data)])
                if (w.buf.length >= 3) w.offs = w.buf.slice(0, 3)
            }
        }
    }
    onCitiesChanged: refresh()
    Component.onCompleted: refresh()
    Timer { interval: 600000; repeat: true; running: true; onTriggered: w.refresh() }

    // row model: local first
    function rowFor(i) {
        var off = i === 0 ? localOff : offs[i - 1]
        var d = new Date(clk.date.getTime() + off * 60000)
        var h = d.getUTCHours(), m = d.getUTCMinutes()
        var mm = (m < 10 ? "0" : "") + m
        var day = Math.floor((clk.date.getTime() + off * 60000) / 86400000)
        var ld = Math.floor((clk.date.getTime() + localOff * 60000) / 86400000)
        var diff = off - localOff
        var dl = day === ld ? "Today" : (day > ld ? "Tomorrow" : "Yesterday")
        var ad = Math.abs(diff)
        var df = diff === 0 ? "" : ", " + (diff > 0 ? "+" : "-") + Math.floor(ad / 60) + "h" + (ad % 60 ? " " + (ad % 60) + "m" : "")
        return {
            name: i === 0 ? "Local" : cities[i - 1].n,
            sub: i === 0 ? Qt.formatDateTime(clk.date, "ddd d MMM") : dl + df,
            time: Preferences.fromHM(h, m).replace(/ (AM|PM)$/, ""),
            ap: use24 ? "" : (h < 12 ? "AM" : "PM"),
            daytime: h >= 6 && h < 18
        }
    }
    // rebuilt whenever the minute, offsets, city set or 12/24 changes
    readonly property var rows: {
        var _d = clk.date; var _o = offs; var _c = cities; var _u = use24
        return [rowFor(0), rowFor(1), rowFor(2), rowFor(3)]
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onPressed: Preferences.setClock24h(!Preferences.clock24h)
    }

    readonly property real pad: 18
    Text {
        id: title
        x: w.pad; y: w.pad - 4
        text: "World clock"
        font.family: M3.font; font.pixelSize: 16; font.weight: Font.Medium
        color: titleArea.containsMouse ? M3.primary : M3.surfaceText
        Behavior on color { ColorAnimation { duration: Motion.widget(150) } }
        MouseArea {
            id: titleArea
            anchors { fill: parent; margins: -4 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: { w.variant = (w.variant + 1) % w.sets.length; w.variantEdited(w.variant) }
        }
    }

    Column {
        x: w.pad; y: w.pad + 28
        width: w.width - w.pad * 2
        readonly property real rowH: (w.height - w.pad * 2 - 28) / 4
        Repeater {
            model: w.rows
            Item {
                id: row
                required property var modelData
                required property int index
                width: parent.width; height: parent.rowH
                readonly property bool hov: rowArea.containsMouse
                transform: Translate { x: row.hov ? 3 : 0
                    Behavior on x { NumberAnimation { duration: Motion.widget(260)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } } }
                Rectangle {
                    visible: row.index > 0
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1; color: NothingStyle.a(M3.surfaceText, 0.08)
                }
                Rectangle {
                    id: sun
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    width: 8; height: 8; radius: Theme.r(4)
                    color: row.modelData.daytime ? M3.primary : NothingStyle.a(M3.surfaceText, 0.2)
                    scale: row.hov ? 1.4 : 1
                    Behavior on scale { NumberAnimation { duration: Motion.widget(260)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                }
                Column {
                    anchors { left: sun.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 0
                    Text {
                        text: row.modelData.name
                        font.family: M3.font; font.pixelSize: 14; font.weight: Font.Medium
                        color: M3.surfaceText
                    }
                    Text {
                        text: row.modelData.sub
                        font.family: M3.font; font.pixelSize: 11
                        color: M3.surfaceVariantText
                    }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Text {
                        text: row.modelData.time
                        font.family: NothingStyle.numFont; font.weight: Font.Bold
                        font.pixelSize: Math.min(26, row.height * 0.5)
                        color: row.index === 0 ? M3.primary : M3.surfaceText
                    }
                    Text {
                        visible: row.modelData.ap !== ""
                        topPadding: Math.min(26, row.height * 0.5) * 0.45
                        text: row.modelData.ap
                        font.family: M3.font; font.pixelSize: 10; font.weight: Font.Medium
                        color: M3.surfaceVariantText
                    }
                }
                MouseArea { id: rowArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
            }
        }
    }
}
