// LayoutPopup.qml - layout-switch toast that grows out of the layout indicator icon.
// Anchored to the indicator's screen rect (passed in as anchorRect), never to the clock.
// Motion is horizontal only: left bar -> slides right, right bar -> slides left,
// top/bottom bars -> slides sideways from the indicator. Auto-dismisses in ~2.5 s and
// updates in place (no duplicate windows) when the layout changes again quickly.
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import "../core"
import "../components"

Item {
    id: root
    property string layoutName: ""
    property bool vertical: false
    property string barPos: "left"          // left | right | top | bottom
    property rect anchorRect: ({ x: 0, y: 0, width: 0, height: 0 })
    property int anchorGen: 0               // bump to force a re-read of anchorRect
    property color accent: Theme.cOnWallAccent
    property color fg: Theme.cFg
    property color bg: Theme.alpha(Theme.cBg, 0.92)
    property real scaleFactor: 1.0

    property bool showing: false
    property string currentLayout: ""
    property string layoutKey: "dwindle"
    visible: showing
    z: 200

    // Resting position: flush against the indicator edge, vertically centred on it.
    readonly property real restX: barPos === "right" ? anchorRect.x - width - 8
                                : barPos === "left" ? anchorRect.x + anchorRect.width + 8
                                : anchorRect.x + anchorRect.width / 2 - width / 2
    readonly property real restY: vertical ? anchorRect.y + anchorRect.height / 2 - height / 2
                                           : BarSettings.slide ? (barPos === "bottom" ? anchorRect.y + anchorRect.height + 5 - height : anchorRect.y - 5)
                                           : (barPos === "bottom" ? anchorRect.y - height - 8
                                                                  : anchorRect.y + anchorRect.height + 8)
    // Hidden offset: purely horizontal, away from the screen edge the popup emerged from.
    readonly property real hiddenDX: barPos === "left" ? -14 : barPos === "right" ? 14 : -14

    x: restX + (showing || BarSettings.slide ? 0 : hiddenDX)
    y: restY + (showing || !BarSettings.slide ? 0 : (barPos === "bottom" ? 1 : -1) * (height + 16))
    width: card.implicitWidth
    height: card.implicitHeight
    readonly property bool busy: slideAnim.running
    opacity: showing ? 1 : 0
    Behavior on y { NumberAnimation { id: slideAnim; duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

    Behavior on x {
        NumberAnimation {
            duration: Motion.bar(320)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.decel
        }
    }
    Behavior on opacity {
        NumberAnimation { duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    }

    function show(name) {
        if (!name) return
        const pretty = prettyName(name)
        currentLayout = pretty
        layoutKey = name.toLowerCase()
        showing = true
        hideTimer.restart()
    }
    function hide() { showing = false }

    Timer {
        id: hideTimer
        interval: 2500
        onTriggered: root.showing = false
    }

    function prettyName(raw) {
        const k = (raw || "").toLowerCase()
        if (k.indexOf("dwindle") >= 0) return "Dwindle"
        if (k.indexOf("master") >= 0) return "Master"
        if (k.indexOf("scroll") >= 0) return "Scrolling"
        if (k.indexOf("monocle") >= 0 || k.indexOf("max") >= 0) return "Monocle"
        return raw ? raw.charAt(0).toUpperCase() + raw.slice(1) : ""
    }

    layer.enabled: BarSettings.shadows && !(BarSettings.slide && !root.vertical)
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowBlur: 0.55
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 2
        shadowColor: Qt.rgba(0, 0, 0, 0.35)
        shadowOpacity: Surface.shadowOpacity
    }

    DockShape {
        visible: BarSettings.slide && !root.vertical
        edge: root.barPos === "bottom" ? "bottom" : "top"
        x: -shoulder
        bodyWidth: card.width
        bodyHeight: card.height
        color: root.bg
    }

    Rectangle {
        id: card
        implicitWidth: row.implicitWidth + 28
        implicitHeight: Math.round(36 * root.scaleFactor)
        radius: Theme.circle(height)
        color: BarSettings.slide && !root.vertical ? "transparent" : root.bg
        border.width: Preferences.bw(Surface.borderWidth)
        border.color: Surface.border

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 10

            Item {
                Layout.preferredWidth: 22 * root.scaleFactor
                Layout.preferredHeight: 18 * root.scaleFactor
                Layout.alignment: Qt.AlignVCenter
                Loader {
                    anchors.centerIn: parent
                    scale: root.scaleFactor
                    sourceComponent: {
                        const k = root.layoutKey
                        if (k.indexOf("master") >= 0) return masterComp
                        if (k.indexOf("scroll") >= 0) return scrollComp
                        if (k.indexOf("monocle") >= 0 || k.indexOf("max") >= 0) return monocleComp
                        return dwindleComp
                    }
                }
            }

            Text {
                text: root.currentLayout
                color: root.fg
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: Math.round(13 * root.scaleFactor)
                font.bold: true
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }

    Component {
        id: dwindleComp
        Item {
            width: 20; height: 16
            Rectangle { x: 0; y: 0; width: 9; height: 7; radius: 1.5; color: root.accent; opacity: 0.95 }
            Rectangle { x: 11; y: 0; width: 9; height: 7; radius: 1.5; color: root.accent; opacity: 0.55 }
            Rectangle { x: 0; y: 9; width: 9; height: 7; radius: 1.5; color: root.accent; opacity: 0.55 }
            Rectangle { x: 11; y: 9; width: 9; height: 7; radius: 1.5; color: root.accent; opacity: 0.35 }
        }
    }
    Component {
        id: masterComp
        Item {
            width: 20; height: 16
            Rectangle { x: 0; y: 0; width: 11; height: 16; radius: 1.5; color: root.accent; opacity: 0.95 }
            Rectangle { x: 13; y: 0; width: 7; height: 7; radius: 1.5; color: root.accent; opacity: 0.55 }
            Rectangle { x: 13; y: 9; width: 7; height: 7; radius: 1.5; color: root.accent; opacity: 0.35 }
        }
    }
    Component {
        id: scrollComp
        Item {
            width: 22; height: 16
            Rectangle { x: 0; y: 2; width: 6; height: 12; radius: 1.5; color: root.accent; opacity: 0.35 }
            Rectangle { x: 8; y: 0; width: 6; height: 16; radius: 1.5; color: root.accent; opacity: 0.95 }
            Rectangle { x: 16; y: 2; width: 6; height: 12; radius: 1.5; color: root.accent; opacity: 0.55 }
        }
    }
    Component {
        id: monocleComp
        Item {
            width: 18; height: 16
            Rectangle {
                anchors.fill: parent
                radius: 2
                color: root.accent
                opacity: 0.9
            }
        }
    }
}
