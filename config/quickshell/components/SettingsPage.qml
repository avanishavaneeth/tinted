// SettingsPage.qml - one page of the settings menu: big title, soft cross-fade, thin scrollbar.
//   SettingsPage { index: 3; current: root.page; title: "Hyprland"; subtitle: "..."; <groups> }
// Set `scrollable: false` for a page that manages its own list (Keybinds): its single child
// then fills the space under the header.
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
    id: pg
    property int index: 0
    property int current: 0
    property string title: ""
    property string subtitle: ""
    property bool scrollable: true
    default property alias content: col.data
    readonly property bool active: current === index

    anchors.fill: parent
    visible: opacity > 0.01
    opacity: active ? 1 : 0
    enabled: active
    Behavior on opacity {
        NumberAnimation { duration: Motion.ms(pg.active ? 220 : 110); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    }
    transform: Translate {
        y: pg.active ? 0 : 10
        Behavior on y {
            NumberAnimation { duration: Motion.ms(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }
    }

    Column {
        id: head
        width: parent.width - 150
        spacing: 3
        Text {
            text: pg.title
            font.family: M3.font
            font.pixelSize: 26
            font.weight: Font.DemiBold
            color: M3.surfaceText
        }
        Text {
            visible: pg.subtitle !== ""
            width: parent.width
            text: pg.subtitle
            wrapMode: Text.WordWrap
            font.family: M3.font
            font.pixelSize: 12
            color: M3.surfaceVariantText
        }
    }

    Flickable {
        id: flick
        anchors.top: head.bottom
        anchors.topMargin: 18
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: pg.scrollable ? 12 : 0
        anchors.bottom: parent.bottom
        clip: true
        interactive: pg.scrollable
        contentHeight: col.height
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3200
        maximumFlickVelocity: 3600

        Column {
            id: col
            width: flick.width
            spacing: 18
            height: pg.scrollable ? implicitHeight + 8 : flick.height
        }
    }

    // thin overlay scrollbar
    Rectangle {
        visible: pg.scrollable && flick.contentHeight > flick.height + 1
        x: pg.width - width
        y: flick.y + flick.visibleArea.yPosition * flick.height
        width: 4
        height: Math.max(28, flick.visibleArea.heightRatio * flick.height)
        radius: 2
        color: M3.surfaceVariantText
        opacity: flick.moving ? 0.55 : 0.18
        Behavior on opacity { NumberAnimation { duration: Motion.ms(200) } }
    }
}
