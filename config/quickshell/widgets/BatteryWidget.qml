// BatteryWidget.qml - batteries of connected devices as four rings, Material 3 style.
//
//   Top left     always this computer: laptop icon + battery, or a plain PC icon on a desktop
//   Other three  KDE Connect (paired + reachable) and connected Bluetooth devices
//   Ring         fills clockwise from the top; accent = normal, error colour = 20% or less
//   Bolt         on top of the ring while charging (KDE Connect reports this; BlueZ does not)
//   Hover        the device icon becomes its percentage, and its name appears in the middle
//   Wheel        pages through when more than three devices are connected
// Colours come from M3 -> Theme -> Matugen (theme.wallpaper.json).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Shapes
import "../core"

Item {
    id: w
    property var host: null

    // ---- data ---------------------------------------------------------------------
    property var phones: []
    property var bluetooth: []

    // KDE Connect first. A phone that is also on Bluetooth is listed once.
    function merge(kde, bt) {
        var out = kde.map(d => Object.assign({}, d))
        for (var i = 0; i < bt.length; i++) {
            var b = bt[i]
            var same = out.find(d => d.name.toLowerCase() === b.name.toLowerCase())
            if (!same) out.push(b)
            else if (same.battery < 0) same.battery = b.battery
        }
        return out
    }
    readonly property var devices: merge(phones, bluetooth)

    // Some wallpapers give Matugen an accent almost equal to its error colour.
    readonly property bool errorLooksLikeAccent: Math.abs(M3.error.r - M3.primary.r)
        + Math.abs(M3.error.g - M3.primary.g) + Math.abs(M3.error.b - M3.primary.b) < 0.25
    readonly property color lowTone: errorLooksLikeAccent ? "#e5484d" : M3.error

    property string hoverName: ""
    property int page: 0
    readonly property int pages: Math.max(1, Math.ceil(devices.length / 3))
    onPagesChanged: page = Math.min(page, pages - 1)

    property var computer: null                 // filled by scripts/chassis.py
    Process {
        running: true
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/chassis.py", "--watch"]
        stdout: SplitParser {
            onRead: data => {
                try {
                    var c = JSON.parse(data)
                    w.computer = { name: c.laptop ? "This laptop" : "This PC", type: c.laptop ? "laptop" : "desktop",
                                   battery: c.battery, charging: c.charging, desktop: !c.laptop }
                } catch (e) {}
            }
        }
    }

    Process {
        running: true
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/devices.py"]
        stdout: SplitParser {
            onRead: data => {
                try {
                    w.bluetooth = JSON.parse(data).devices.filter(d => d.kind === "bluetooth")
                        .map(d => ({ name: d.name, type: d.icon, battery: d.battery, charging: false }))
                } catch (e) {}
            }
        }
    }
    Process {
        id: kde
        command: ["python3", Quickshell.shellDir + "/scripts/kdeconnectctl.py", "list"]
        stdout: StdioCollector { id: kdeOut }
        onExited: {
            try {
                w.phones = JSON.parse(kdeOut.text).devices.filter(d => d.paired && d.reachable)
                    .map(d => ({ name: d.name, type: d.type || "phone",
                                 battery: d.battery, charging: d.charging }))
            } catch (e) { w.phones = [] }
        }
    }
    Timer { interval: 10000; repeat: true; triggeredOnStart: true; running: true; onTriggered: kde.running = true }

    // ---- icons: 24x24 filled paths -----------------------------------------------
    readonly property var icons: ({
        "laptop":    "M5 5h14a1 1 0 0 1 1 1v10H4V6a1 1 0 0 1 1-1z M6 7v7h12V7z M2 17h20v1a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1z",
        "desktop":   "M3 4h18v12H3z M5 6v8h14V6z M10 16h4v3h3v2H7v-2h3z",
        "phone":     "M8 2h8a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z M8 5v13h8V5z",
        "tablet":    "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z M5 5v14h14V5z",
        "speaker":   "M5 7c0-5 14-5 14 0v10c0 5-14 5-14 0z M7 7c0 2.6 10 2.6 10 0 0-2.6-10-2.6-10 0z",
        "earbuds":   "M7 3a4 4 0 0 1 4 4v1a3 3 0 0 1-2 2.8V20a1.5 1.5 0 0 1-3 0v-9a4 4 0 0 1 1-8z M17 3a4 4 0 0 1 1 8v9a1.5 1.5 0 0 1-3 0v-9.2A3 3 0 0 1 13 8V7a4 4 0 0 1 4-4z",
        "headphones":"M12 3a9 9 0 0 1 9 9v6a3 3 0 0 1-3 3h-2v-8h3v-1a7 7 0 0 0-14 0v1h3v8H6a3 3 0 0 1-3-3v-6a9 9 0 0 1 9-9z",
        "mouse":     "M12 2a7 7 0 0 1 7 7v6a7 7 0 0 1-14 0V9a7 7 0 0 1 7-7z M11 5v5h2V5z",
        "keyboard":  "M2 6h20v12H2z M5 9v2h2V9z M9 9v2h2V9z M13 9v2h2V9z M17 9v2h2V9z M7 14v2h10v-2z",
        "gamepad":   "M7 6h10c4 0 6 8 5 11-1 2-3 2-5-1l-1-1H8l-1 1c-2 3-4 3-5 1-1-3 1-11 5-11z M7 8.5v1.5H5.500v2H7v1.500h2V12h1.500v-2H9V8.500z",
        "watch":     "M9 2h6l1 4H8z M8 7h8a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2z M8 18h8l-1 4H9z",
        "bluetooth": "M11 2l7 6-4.500 4 4.500 4-7 6v-8l-4 3.500-1.500-1.500L10 12 5.500 8 7 6.500l4 3.500z M13 6.500v3L15 8z M13 14.500v3L15 16z",
        "bolt":      "M14 1L4 14h6l-1 9 11-14h-7z"
    })
    // BlueZ icon names / KDE Connect device types -> one of the paths above
    function iconFor(type, name) {
        var n = (name || "").toLowerCase(), t = type || ""
        if (/buds|airpods|pods\b/.test(n)) return "earbuds"
        if (/watch|band\b/.test(n)) return "watch"
        if (t.indexOf("head") >= 0) return "headphones"
        if (t === "audio-card" || t.indexOf("speaker") >= 0 || /speaker|soundbar/.test(n)) return "speaker"
        if (t.indexOf("audio") === 0) return "headphones"
        if (t.indexOf("phone") >= 0 || t === "smartphone") return "phone"
        if (t.indexOf("tablet") >= 0) return "tablet"
        if (t.indexOf("laptop") >= 0) return "laptop"
        if (t === "computer" || t === "desktop") return "desktop"
        if (t.indexOf("mouse") >= 0) return "mouse"
        if (t.indexOf("keyboard") >= 0) return "keyboard"
        if (t.indexOf("gaming") >= 0) return "gamepad"
        return "bluetooth"
    }

    // ---- the tile ------------------------------------------------------------------
    Rectangle {
        id: tile
        anchors.centerIn: parent
        width: Math.min(w.width, w.height); height: width
        radius: 28                               // Material 3 "extra large" corner
        color: M3.a(M3.surfaceContainer, BarSettings.panelAlpha)

        Repeater {
            model: 4
            Item {
                id: ring
                required property int index
                // slot 0 is reserved for this computer; null = empty slot
                readonly property var dev: index === 0 ? w.computer : (w.devices[w.page * 3 + index - 1] || null)
                width: tile.width * 0.39; height: width
                x: tile.width * (index % 2 === 0 ? 0.272 : 0.728) - width / 2
                y: tile.height * (index < 2 ? 0.272 : 0.728) - height / 2
                readonly property bool known: dev !== null && dev.battery >= 0
                readonly property bool charging: dev !== null && dev.charging === true
                readonly property color tone: known && dev.battery <= 20 && !charging ? w.lowTone : M3.primary
                readonly property real stroke: width * 0.11
                // Material 3: indicator and track never touch (gap + two half caps, in degrees)
                readonly property real gap: shown > 0 ? (stroke * 1.6) / ((width - stroke) / 2) * 180 / Math.PI : 0
                property real shown: known ? Math.min(100, dev.battery) / 100 : 0
                Behavior on shown { NumberAnimation { duration: Motion.widget(700)
                    easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {                              // track
                        fillColor: "transparent"; strokeWidth: ring.stroke
                        strokeColor: 360 * (1 - ring.shown) > 2 * ring.gap ? M3.primaryContainer : "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: ring.width / 2; centerY: ring.height / 2
                            radiusX: (ring.width - ring.stroke) / 2; radiusY: radiusX
                            startAngle: -90 + 360 * ring.shown + ring.gap
                            sweepAngle: Math.max(0, 360 * (1 - ring.shown) - 2 * ring.gap)
                        }
                    }
                    ShapePath {                              // level
                        fillColor: "transparent"; strokeWidth: ring.stroke
                        strokeColor: ring.shown > 0 ? ring.tone : "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: ring.width / 2; centerY: ring.height / 2
                            radiusX: (ring.width - ring.stroke) / 2; radiusY: radiusX
                            startAngle: -90; sweepAngle: 360 * ring.shown
                        }
                    }
                }

                Rectangle {                              // Material state layer
                    anchors.centerIn: parent
                    width: ring.width - 2 * ring.stroke - 4; height: width; radius: width / 2
                    color: M3.a(M3.surfaceText, ring.hovering ? M3.stateHover : 0)
                    Behavior on color { ColorAnimation { duration: Motion.widget(160) } }
                }

                BatteryGlyph {
                    anchors.centerIn: parent
                    visible: ring.dev !== null
                    opacity: hover.hovered && ring.known ? 0 : 1
                    size: ring.width * 0.46
                    path: ring.dev ? w.icons[w.iconFor(ring.dev.type, ring.dev.name)] : ""
                    Behavior on opacity { NumberAnimation { duration: Motion.widget(160) } }
                }
                Text {
                    anchors.centerIn: parent
                    opacity: hover.hovered && ring.known ? 1 : 0
                    text: ring.known ? ring.dev.battery + "%" : ""
                    font.family: M3.font; font.pixelSize: ring.width * 0.23; font.weight: Font.DemiBold
                    color: M3.surfaceText
                    Behavior on opacity { NumberAnimation { duration: Motion.widget(160) } }
                }

                Rectangle {                                  // charging badge
                    visible: ring.charging
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: ring.stroke / 2 - height / 2
                    width: ring.width * 0.3; height: width; radius: width / 2
                    color: ring.tone
                    border.width: 2; border.color: M3.surfaceContainer
                }
                BatteryGlyph {
                    visible: ring.charging
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: ring.stroke / 2 - height / 2
                    size: ring.width * 0.19
                    path: w.icons.bolt
                    ink: M3.primaryText
                }

                HoverHandler { id: hover }
                onHoveringChanged: {
                    if (hovering) w.hoverName = dev.name + (known || dev.desktop ? "" : " \u00b7 no battery reported")
                    else w.hoverName = ""
                }
                readonly property bool hovering: hover.hovered && dev !== null
            }
        }

        Rectangle {                                  // device name while hovering a ring
            visible: w.hoverName !== ""
            anchors.centerIn: parent
            width: Math.min(tile.width - 16, nameText.implicitWidth + 16); height: nameText.implicitHeight + 8
            radius: M3.cornerXS
            color: M3.surfaceText                    // inverse surface (tooltip)
            Text {
                id: nameText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, tile.width - 32)
                elide: Text.ElideRight
                text: w.hoverName
                font.family: M3.font; font.pixelSize: 11
                color: M3.surface
            }
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => w.page = (w.page + (event.angleDelta.y < 0 ? 1 : w.pages - 1)) % w.pages
        }
    }
}
