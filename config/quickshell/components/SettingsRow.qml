// SettingsRow.qml - title + optional description on the left, controls on the right.
//   SettingsRow { title: "Blur"; desc: "..."; SettingsSwitch { ... } }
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
    id: r
    property string title: ""
    property string desc: ""
    property bool divider: true
    default property alias controls: slot.data

    width: parent ? parent.width : 400
    // Wide controls (chip grids) drop below the text instead of overlapping the next row.
    readonly property bool stacked: slot.implicitWidth + 300 > width   // keep >= 300 px for the text
    height: stacked ? textCol.implicitHeight + slot.implicitHeight + 28
                    : Math.max(52, textCol.implicitHeight + 20, slot.implicitHeight + 16)

    // soft hover tint so a row reads as one tappable unit
    Rectangle {
        anchors.fill: parent
        color: M3.surfaceText
        opacity: hh.hovered ? 0.04 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.ms(100) } }
    }
    HoverHandler { id: hh }

    Column {
        id: textCol
        anchors.left: parent.left
        anchors.leftMargin: 16
        anchors.right: r.stacked ? parent.right : slot.left
        anchors.rightMargin: 14
        anchors.top: r.stacked ? parent.top : undefined
        anchors.topMargin: 10
        anchors.verticalCenter: r.stacked ? undefined : parent.verticalCenter
        spacing: 1
        Text {
            width: textCol.width
            text: r.title
            elide: Text.ElideRight
            font.family: M3.font
            font.pixelSize: 14
            font.weight: Font.Medium
            color: M3.surfaceText
        }
        Text {
            width: textCol.width
            visible: r.desc !== ""
            text: r.desc
            wrapMode: Text.WordWrap
            font.family: M3.font
            font.pixelSize: 11
            color: M3.surfaceVariantText
            lineHeight: 1.15
        }
    }

    Row {
        id: slot
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.bottom: r.stacked ? parent.bottom : undefined
        anchors.bottomMargin: 12
        anchors.verticalCenter: r.stacked ? undefined : parent.verticalCenter
        spacing: 6
    }

    Rectangle {
        visible: r.divider
        anchors.left: parent.left
        anchors.leftMargin: 16
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: M3.a(M3.outlineVariant, 0.55)
    }
}
