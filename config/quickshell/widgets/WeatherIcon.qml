import QtQuick
import QtQuick.Shapes
import "../core"

// Flat, SF-style weather symbol drawn from simple shapes. No halo or glow.
// Motion is small and physical: rays turn, clouds drift, rain and snow fall.
Item {
    id: fx

    property int code: 0
    property bool isDay: true
    property real size: 44
    property bool animate: false
    signal activated()

    readonly property string kind: {
        const c = code
        if (c === 0) return isDay ? "sun" : "moon"
        if (c <= 2) return "partly"
        if (c === 45 || c === 48) return "fog"
        if (c === 65 || c === 82 || c === 67 || c === 57) return "pour"
        if (c >= 51 && c <= 64 || c === 66 || c === 80 || c === 81) return "rain"
        if (c >= 71 && c <= 77 || c === 85 || c === 86) return "snow"
        if (c >= 95) return "storm"
        return "cloud"
    }
    readonly property bool wet: kind === "rain" || kind === "pour" || kind === "storm"
    readonly property bool cloudy: wet || kind === "cloud" || kind === "partly" || kind === "snow"
    readonly property bool moving: animate && visible && Motion.ambient
    readonly property real u: size / 100
    readonly property color sunColor: "#ffcc33"
    readonly property color rainColor: "#5ac8fa"
    // opaque, so the overlapping cloud parts read as one shape
    readonly property color cloudColor: Qt.tint(Theme.cBg, Theme.alpha(Theme.cFg, 0.86))

    // one shared clock, 0..1, for everything that falls or drifts
    property real t: 0
    NumberAnimation on t { from: 0; to: 1; duration: 2400; loops: Animation.Infinite; running: fx.moving }
    readonly property real wave: Math.sin(t * Math.PI * 2)

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Item {
        anchors.fill: parent
        scale: hover.hovered ? 1.025 : 1
        Behavior on scale { NumberAnimation { duration: Motion.widget(170); easing.type: Easing.OutCubic } }

        Item {  // sun
            visible: fx.kind === "sun" || (fx.kind === "partly" && fx.isDay)
            readonly property bool small: fx.kind === "partly"
            x: (small ? 40 : 0) * fx.u
            y: (small ? 2 : 0) * fx.u
            width: fx.size
            height: fx.size
            scale: small ? 0.62 : 1
            transformOrigin: Item.TopLeft
            Rectangle {
                anchors.centerIn: parent
                width: 44 * fx.u; height: width; radius: width / 2
                color: fx.sunColor
                antialiasing: true
            }
            Item {
                anchors.fill: parent
                RotationAnimation on rotation { from: 0; to: 360; duration: 32000; loops: Animation.Infinite; running: fx.moving }
                Repeater {
                    model: 8
                    Item {
                        required property int index
                        anchors.fill: parent
                        rotation: index * 45
                        Rectangle {
                            x: 46.5 * fx.u; y: 6 * fx.u
                            width: 7 * fx.u; height: 14 * fx.u; radius: width / 2
                            color: fx.sunColor
                            antialiasing: true
                        }
                    }
                }
            }
        }

        Shape {  // crescent moon
            visible: fx.kind === "moon" || (fx.kind === "partly" && !fx.isDay)
            x: (fx.kind === "partly" ? 38 : 0) * fx.u
            width: 100; height: 100
            scale: fx.u * (fx.kind === "partly" ? 0.65 : 1)
            transformOrigin: Item.TopLeft
            rotation: fx.wave * 3
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: "#c9d6ff"
                PathSvg { path: "M58 16 C34 18 18 34 18 54 C18 74 35 88 54 88 C68 88 80 80 85 68 C62 74 42 60 42 40 C42 30 48 21 58 16 Z" }
            }
        }

        Item {  // cloud
            visible: fx.cloudy
            width: fx.size; height: fx.size
            x: fx.wave * 1.8 * fx.u
            y: (fx.kind === "cloud" ? 8 : fx.kind === "partly" ? 12 : -6) * fx.u
            Rectangle { x: 10 * fx.u; y: 46 * fx.u; width: 80 * fx.u; height: 34 * fx.u; radius: height / 2; color: fx.cloudColor; antialiasing: true }
            Rectangle { x: 22 * fx.u; y: 34 * fx.u; width: 34 * fx.u; height: width; radius: width / 2; color: fx.cloudColor; antialiasing: true }
            Rectangle { x: 38 * fx.u; y: 22 * fx.u; width: 44 * fx.u; height: width; radius: width / 2; color: fx.cloudColor; antialiasing: true }
        }

        Repeater {  // rain
            model: fx.wet ? (fx.kind === "pour" ? 4 : 3) : 0
            Rectangle {
                required property int index
                readonly property real p: (fx.t * 3 + index * 0.37) % 1
                x: (26 + index * (fx.kind === "pour" ? 15 : 21)) * fx.u - p * 4 * fx.u
                y: (77 + p * 13) * fx.u
                width: 5.5 * fx.u; height: 12 * fx.u; radius: width / 2
                rotation: 18
                color: fx.rainColor
                opacity: fx.moving ? Math.min(1, Math.sin(p * Math.PI) * 1.8) : 1
                visible: fx.kind !== "storm" || index !== 1
                antialiasing: true
            }
        }

        Repeater {  // snow
            model: fx.kind === "snow" ? 3 : 0
            Rectangle {
                required property int index
                readonly property real p: (fx.t + index * 0.33) % 1
                x: (27 + index * 20) * fx.u + Math.sin(p * Math.PI * 2) * 3 * fx.u
                y: (77 + p * 14) * fx.u
                width: 8 * fx.u; height: width; radius: width / 2
                color: fx.cloudColor
                opacity: fx.moving ? Math.min(1, Math.sin(p * Math.PI) * 1.8) : 1
                antialiasing: true
            }
        }

        Shape {  // lightning: a quick double dip in brightness, no screen flash
            visible: fx.kind === "storm"
            width: 100; height: 100
            scale: fx.u
            transformOrigin: Item.TopLeft
            opacity: fx.moving && ((fx.t > 0.70 && fx.t < 0.74) || (fx.t > 0.80 && fx.t < 0.84)) ? 0.35 : 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: fx.sunColor
                PathSvg { path: "M50 62 L38 83 L48 83 L44 99 L63 74 L52 74 L59 62 Z" }
            }
        }

        Repeater {  // fog
            model: fx.kind === "fog" ? 4 : 0
            Rectangle {
                required property int index
                x: ((index % 2 ? 20 : 10) + fx.wave * (index % 2 ? -5 : 5)) * fx.u
                y: (24 + index * 16) * fx.u
                width: 70 * fx.u; height: 8 * fx.u; radius: height / 2
                color: fx.cloudColor
                opacity: 1 - index * 0.13
                antialiasing: true
            }
        }
        HoverHandler { id: hover }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: fx.activated()
    }
}
