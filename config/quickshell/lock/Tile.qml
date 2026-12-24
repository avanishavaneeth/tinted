import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

// Pill-shaped quick-settings button. Static presentation; no hover wiggle or spring.
Item {
    id: root

    property string glyph: ""
    property string title: ""
    property string subtitle: ""
    property bool active: false
    property real u: 1
    property string fontFamily: "JetBrainsMono Nerd Font"

    property color ink: "#1d4739"
    property color inkText: "#f2f7f2"
    property color glass: "#d9e5dc"
    property color muted: "#5f7d6e"

    signal clicked()

    implicitWidth: 224 * u
    implicitHeight: 78 * u


    Rectangle {
        anchors.fill: parent
        radius: Theme.circle(height)
        color: root.active ? root.ink : root.glass
        opacity: root.active ? 1 : 0.85
    }

    Rectangle {
        id: bubble
        width: root.height - 20 * root.u
        height: width
        radius: Theme.circle(width)
        x: 10 * root.u
        anchors.verticalCenter: parent.verticalCenter
        color: root.active ? Qt.alpha(root.inkText, 0.2) : Qt.alpha(root.ink, 0.15)

        Text {
            id: glyphText
            anchors.centerIn: parent
            text: root.glyph
            font.pixelSize: 26 * root.u
            color: root.active ? root.inkText : root.ink
        }
    }

    Column {
        anchors.left: bubble.right
        anchors.leftMargin: 14 * root.u
        anchors.right: parent.right
        anchors.rightMargin: 14 * root.u
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2 * root.u

        Text {
            width: parent.width
            text: root.title
            elide: Text.ElideRight
            font.pixelSize: 15 * root.u
            font.weight: Font.Bold
            font.letterSpacing: 1 * root.u
            font.family: root.fontFamily
            color: root.active ? root.inkText : root.ink
        }
        Text {
            width: parent.width
            text: root.subtitle
            elide: Text.ElideRight
            font.pixelSize: 10 * root.u
            font.letterSpacing: 1 * root.u
            font.family: root.fontFamily
            color: root.active ? Qt.alpha(root.inkText, 0.7) : root.muted
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
