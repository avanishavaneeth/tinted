// SystemWidget.qml - live stats.
//
//   Hover a row    it lifts, the bar thickens and shows its percentage
//   Tap a row      the bar drains and springs back to its value (and flips value <-> percent)
//   Tap "System"   every bar drains at once, then refills one after the other
// Reuses scripts/sysinfo.py (one JSON line every ~1.5 s). The process only runs while a System card exists.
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
    property var s: ({ cpu: 0, mem_total: 1, mem_used: 0, disk_total: 1, disk_used: 0,
                       temp: null, battery: null, charging: false, uptime: 0, gpu_usage: null, gpu_name: "" })
    property int refillTick: 0
    property string exportStatus: ""

    function gb(b) { return (Number(b || 0) / 1073741824).toFixed(1) }
    function upt(sec) {
        sec = Math.max(0, Number(sec || 0))
        var h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60)
        return h > 0 ? h + "h " + m + "m" : m + "m"
    }
    function pct(v) { return (v === null || v === undefined || v < 0) ? "N/A" : Math.round(Number(v)) + "%" }

    Process {
        running: true
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/sysinfo.py"]
        stdout: SplitParser {
            onRead: data => { try { w.s = JSON.parse(data) } catch (e) {} }
        }
    }

    component StatBar: Item {
        id: bar
        property string label
        property string value
        property real ratio: 0
        property int order: 0
        property int refillTick: 0
        property bool showPct: false
        height: 38

        readonly property bool hovered: ma.containsMouse
        property real shown: ratio
        property real fillCap: 1
        Behavior on shown { NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        // drain + refill (used by tapping the bar or the title)
        function drain(delay) { drainAnim.delay = delay; drainAnim.restart() }
        onRefillTickChanged: drain(order * 120)
        SequentialAnimation {
            id: drainAnim
            property int delay: 0
            PauseAnimation { duration: Motion.widget(drainAnim.delay) }
            NumberAnimation { target: bar; property: "fillCap"; to: 0; duration: Motion.widget(160)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
            NumberAnimation { target: bar; property: "fillCap"; to: 1; duration: Motion.widget(900)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }

        transform: Translate { x: bar.hovered ? 3 : 0
            Behavior on x { NumberAnimation { duration: Motion.widget(260)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } } }

        Text {
            text: bar.label
            font.family: M3.font; font.pixelSize: 12
            color: bar.hovered ? M3.primary : M3.surfaceVariantText
            Behavior on color { ColorAnimation { duration: Motion.widget(140) } }
        }
        Text {
            id: val
            anchors.right: parent.right
            text: bar.showPct ? Math.round(bar.ratio * 100) + "%" : bar.value
            font.family: M3.font; font.pixelSize: 12; color: M3.surfaceText
            scale: bar.hovered ? 1.08 : 1
            transformOrigin: Item.Right
            Behavior on scale { NumberAnimation { duration: Motion.widget(240)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
            onTextChanged: valKick.restart()
            SequentialAnimation {
                id: valKick
                NumberAnimation { target: val; property: "opacity"; to: 0.3; duration: Motion.widget(60) }
                NumberAnimation { target: val; property: "opacity"; to: 1; duration: Motion.widget(220) }
            }
        }
        Rectangle {
            id: trackBg
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: bar.hovered ? 14 : 10
            radius: height / 2
            color: M3.surfaceContainerHigh
            Behavior on height { NumberAnimation { duration: Motion.widget(260)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
            Rectangle {
                height: parent.height; radius: height / 2
                width: Math.max(height, parent.width * Math.min(1.04, Math.max(0, bar.shown)) * bar.fillCap)
                color: bar.ratio > 0.9 ? M3.error : M3.primary
                Behavior on color { ColorAnimation { duration: Motion.widget(300) } }
            }
        }
        MouseArea {
            id: ma
            anchors { fill: parent; margins: -3 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: m => {
                bar.drain(0)
                bar.showPct = !bar.showPct
            }
        }
    }

    Column {
        anchors { fill: parent; margins: 20 }
        spacing: 10
        Text {
            id: title
            text: "System"
            font.family: M3.font; font.pixelSize: 16; font.weight: Font.Medium
            color: titleArea.containsMouse ? M3.primary : M3.surfaceText
            Behavior on color { ColorAnimation { duration: Motion.widget(150) } }
            MouseArea {
                id: titleArea
                anchors { fill: parent; margins: -4 }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: m => {
                    w.refillTick++
                }
            }
        }
        StatBar {
            width: parent.width
            label: "CPU"; value: Math.round(w.s.cpu) + "%"; ratio: w.s.cpu / 100
            order: 0; refillTick: w.refillTick
        }
        StatBar {
            width: parent.width
            label: "Memory"; value: w.gb(w.s.mem_used) + " / " + w.gb(w.s.mem_total) + " GB"
            ratio: w.s.mem_used / Math.max(1, w.s.mem_total)
            order: 1; refillTick: w.refillTick
        }
        StatBar {
            width: parent.width
            label: "Disk"; value: w.gb(w.s.disk_used) + " / " + w.gb(w.s.disk_total) + " GB"
            ratio: w.s.disk_used / Math.max(1, w.s.disk_total)
            order: 2; refillTick: w.refillTick
        }
        Text {
            width: parent.width
            elide: Text.ElideRight
            font.family: M3.font; font.pixelSize: 11; color: M3.surfaceVariantText
            text: "up " + w.upt(w.s.uptime)
                + (w.s.temp !== null && w.s.temp !== undefined ? "  ·  " + Math.round(w.s.temp) + "°C" : "")
                + (w.s.battery !== null && w.s.battery !== undefined
                    ? "  ·  " + w.s.battery + "%" + (w.s.charging ? " ⚡" : "") : "")
                + (w.s.gpu_usage !== null && w.s.gpu_usage !== undefined && w.s.gpu_usage >= 0
                    ? "  ·  GPU " + Math.round(w.s.gpu_usage) + "%" : "")
                + (w.s.gpu_temp !== null && w.s.gpu_temp !== undefined && w.s.gpu_temp > 0
                    ? " " + Math.round(w.s.gpu_temp) + "°C" : "")
        }

        Row {
            width: parent.width
            spacing: 8
            Rectangle {
                radius: Theme.r(10)
                color: exportArea.containsMouse ? M3.primaryContainer : M3.surfaceContainerHigh
                implicitWidth: exportLabel.implicitWidth + 16
                implicitHeight: 24
                Behavior on color { ColorAnimation { duration: Motion.widget(120) } }
                Text {
                    id: exportLabel
                    anchors.centerIn: parent
                    text: exportProc.running ? "Exporting..." : "Export report"
                    font.family: M3.font; font.pixelSize: 10; color: M3.surfaceText
                }
                MouseArea {
                    id: exportArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !exportProc.running
                    onPressed: { w.exportStatus = ""; exportProc.running = true }
                }
            }
            Text {
                width: Math.max(0, parent.width - 96)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle
                font.family: M3.font; font.pixelSize: 10; color: M3.surfaceVariantText
                text: w.exportStatus
            }
        }
    }

    Process {
        id: exportProc
        running: false
        command: ["bash", Quickshell.shellDir + "/scripts/export-system-report.sh", "json"]
        stdout: SplitParser {
            onRead: data => {
                const t = (data || "").trim()
                if (t) w.exportStatus = "Saved: " + t
            }
        }
        stderr: SplitParser {
            onRead: data => {
                const t = (data || "").trim()
                if (t) w.exportStatus = "Error: " + t
            }
        }
        onExited: code => {
            if (code !== 0 && !w.exportStatus) w.exportStatus = "Export failed (" + code + ")"
        }
    }
}
