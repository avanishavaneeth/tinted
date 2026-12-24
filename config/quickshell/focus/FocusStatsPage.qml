// FocusStatsPage.qml - how much you studied (from the Pomodoro log), how much time went to
// YouTube / social in Zen Browser (from its history), and what that means for today's target.
// Browser time is an estimate: history stores when a page was opened, not how long it stayed.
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
    id: page
    property bool active: false
    onActiveChanged: if (active) FocusState.refreshStats()

    readonly property var st: FocusState.stats
    readonly property var coach: st ? st.coach : null
    readonly property var scr: st ? st.screen : null

    function hm(min) {
        const m = Math.round(min || 0)
        return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60 < 10 ? "0" : "") + (m % 60) + " m" : m + " m"
    }

    // ---- top: target ring + headline numbers ------------------------------------------------
    Item {
        id: topRow
        anchors.top: parent.top
        anchors.left: parent.left; anchors.right: parent.right
        height: 150

        Item {
            id: ring
            width: 140; height: 140
            Shape {
                anchors.fill: parent; layer.enabled: true; layer.samples: 4
                ShapePath {
                    strokeColor: Look.tonal; strokeWidth: 11; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 70; centerY: 70; radiusX: 62; radiusY: 62; startAngle: -90; sweepAngle: 359.9 }
                }
                ShapePath {
                    strokeColor: Look.accent; strokeWidth: 11; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: 70; centerY: 70; radiusX: 62; radiusY: 62; startAngle: -90
                        sweepAngle: Math.max(0.01, 359.9 * (page.coach ? page.coach.progress : 0))
                        Behavior on sweepAngle { NumberAnimation { duration: Motion.panel(500); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                }
            }
            Column {
                anchors.centerIn: parent
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: page.hm(page.st ? page.st.todayMinutes : 0)
                    color: Look.ink; font.family: Appearance.font; font.pixelSize: 24; font.weight: Font.Light }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Look.micro("today")
                    color: Look.inkFaint; font.family: Appearance.font; font.pixelSize: 10; font.letterSpacing: Look.microSpacing }
            }
        }

        Row {
            anchors.left: ring.right; anchors.leftMargin: 26
            anchors.verticalCenter: ring.verticalCenter
            spacing: 14
            Repeater {
                model: [
                    { v: page.coach ? page.hm(page.coach.targetMinutes) : "-", t: "Goal" },
                    { v: page.st ? page.hm(page.st.weekMinutes) : "-", t: "7 days" },
                    { v: page.st ? page.st.streakDays + " d" : "-", t: "Streak" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: 92; height: 76; radius: Look.rInner; color: Look.tonal
                    Column {
                        anchors.centerIn: parent; spacing: 3
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.v
                            color: Look.ink; font.family: Appearance.font; font.pixelSize: 17 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Look.micro(modelData.t)
                            color: Look.inkFaint; font.family: Appearance.font; font.pixelSize: 10; font.letterSpacing: Look.microSpacing }
                    }
                }
            }
        }
    }

    // ---- week bars + screen time ------------------------------------------------------------------
    Item {
        id: lower
        anchors.top: topRow.bottom; anchors.topMargin: 28
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom

        Item {   // study per day (last 7 days) with entertainment time as a thin marker
            id: week
            width: parent.width; height: parent.height
            Text { id: wh; width: parent.width; elide: Text.ElideRight; text: Look.micro("Study, last 7 days"); color: Look.inkFaint
                font.family: Appearance.font; font.pixelSize: Look.microSize; font.letterSpacing: Look.microSpacing }
            Row {
                id: bars
                anchors.top: wh.bottom; anchors.topMargin: 12
                anchors.left: parent.left; anchors.right: parent.right
                height: parent.height - wh.height - 40
                spacing: 8
                readonly property real peak: {
                    let m = 60
                    if (page.st) for (const d of page.st.weekly) m = Math.max(m, d.minutes)
                    return m
                }
                Repeater {
                    model: page.st ? page.st.weekly : []
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: (bars.width - 6 * 8) / 7; height: bars.height
                        readonly property bool today: index === 6
                        Rectangle {
                            anchors.bottom: lab.top; anchors.bottomMargin: 6
                            width: parent.width; radius: Math.min(width / 2, Look.rChip)
                            height: Math.max(8, (bars.height - 26) * modelData.minutes / bars.peak)
                            color: today ? Look.accent : Look.tonalHot
                            Behavior on height { NumberAnimation { duration: Motion.panel(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        }
                        Text { id: lab; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.weekday.toUpperCase(); color: today ? Look.ink : Look.inkFaint
                            font.family: Appearance.font; font.pixelSize: 10; font.letterSpacing: 1 }
                    }
                }
            }
        }
    }
}
