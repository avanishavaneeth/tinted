// SettingsGroup.qml - a titled rounded card that stacks SettingsRows (iOS "inset grouped" look).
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
    id: g
    property string title: ""
    property string footer: ""
    default property alias content: col.data

    width: parent ? parent.width : 400
    implicitHeight: head.height + card.height + (foot.visible ? foot.height + 8 : 0)

    Text {
        id: head
        height: g.title !== "" ? 24 : 0
        visible: g.title !== ""
        leftPadding: 6
        verticalAlignment: Text.AlignVCenter
        text: g.title.toUpperCase()
        font.family: M3.font
        font.pixelSize: 11
        font.letterSpacing: 0.8
        font.weight: Font.Medium
        color: M3.surfaceVariantText
    }
    Rectangle {
        id: card
        y: head.height
        width: g.width
        height: Math.max(0, col.implicitHeight - 1)   // the last row's divider falls outside and is clipped
        radius: M3.cornerL
        color: M3.surfaceContainer
        border.width: Preferences.bw(1)
        border.color: M3.a(M3.outline, 0.10)
        clip: true
        Column { id: col; width: parent.width }
    }
    Text {
        id: foot
        y: card.y + card.height + 6
        width: g.width
        visible: g.footer !== ""
        leftPadding: 6
        wrapMode: Text.WordWrap
        text: g.footer
        font.family: M3.font
        font.pixelSize: 11
        color: M3.surfaceVariantText
        lineHeight: 1.2
    }
}
