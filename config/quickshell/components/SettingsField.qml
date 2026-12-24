// SettingsField.qml - one-line text field for a settings row (Enter or leaving the field saves).
//   SettingsField { text: saved; placeholder: "..."; secret: true; onSubmitted: v => save(v) }
// `secret` hides the characters; the eye button reveals them while you check what you typed.
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Rectangle {
    id: f
    property string text: ""            // the saved value; the field follows it
    property string placeholder: ""
    property bool secret: false
    property bool revealed: false
    signal submitted(string value)

    implicitWidth: 250
    implicitHeight: 34
    width: implicitWidth
    height: implicitHeight
    radius: Theme.r(10)
    color: M3.surfaceContainerHigh
    border.width: Preferences.bw(input.activeFocus ? 1.5 : 0)
    border.color: M3.primary
    Behavior on border.width { NumberAnimation { duration: Motion.ms(120) } }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: f.secret ? 62 : 36
        verticalAlignment: TextInput.AlignVCenter
        font.family: M3.font
        font.pixelSize: 13
        color: M3.surfaceText
        clip: true
        selectByMouse: true
        autoScroll: true
        text: f.text
        echoMode: f.secret && !f.revealed ? TextInput.Password : TextInput.Normal
        passwordCharacter: "\u2022"
        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
        onEditingFinished: { if (text.trim() !== f.text) f.submitted(text.trim()) }
    }
    Connections { target: f; function onTextChanged() { input.text = f.text } }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text === "" && !input.activeFocus
        text: f.placeholder
        font.family: M3.font
        font.pixelSize: 13
        color: M3.surfaceVariantText
        opacity: 0.7
    }

    // reveal
    Text {
        visible: f.secret
        anchors.right: clearBtn.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: f.revealed ? "\udb80\ude09" : "\udb80\ude08"
        font.family: M3.font
        font.pixelSize: 15
        color: M3.surfaceVariantText
        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: f.revealed = !f.revealed }
    }
    // clear
    Text {
        id: clearBtn
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text !== ""
        text: "\udb80\udd56"
        font.family: M3.font
        font.pixelSize: 14
        color: M3.surfaceVariantText
        MouseArea {
            anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
            onClicked: { input.text = ""; f.submitted("") }
        }
    }
}
