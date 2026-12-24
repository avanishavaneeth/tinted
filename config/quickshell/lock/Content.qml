import QtQuick
import "../core"

// Bioma-inspired lock composition for Irodori.
// Keep the interface deliberately still: no pulsing, scaling, colour cycling,
// expanding tiles, shakes, fades, or animated transitions.
Item {
    id: root

    property real u: Math.max(0.72, Math.min(1.35, height / 900, width / 1440))
    property string userName: ""
    property bool busy: false
    property bool failed: false
    property string fontFamily: Appearance.font
    signal submitted(string password)

    function focusInput() { passwordInput.forceActiveFocus() }
    function clear() { passwordInput.text = "" }
    function showFailure() {
        failed = true
        passwordInput.text = ""
    }
    function submit() {
        if (passwordInput.text.length > 0 && !busy)
            submitted(passwordInput.text)
    }

    // Static, text-only clock. It updates once per second without a transition.
    Timer {
        id: clockTick
        property date now: new Date()
        interval: 15000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: now = new Date()
    }

    Column {
        id: composition
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.88, 440 * root.u)
        spacing: 18 * root.u

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Preferences.time(clockTick.now)
            color: Theme.cFg
            font.family: root.fontFamily
            font.pixelSize: 76 * root.u
            font.weight: Font.Light
            font.letterSpacing: -1.5 * root.u
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Qt.formatDate(clockTick.now, "dddd, d MMMM")
            color: Theme.cLabel2
            font.family: root.fontFamily
            font.pixelSize: 15 * root.u
            font.weight: Font.Normal
        }

        Item { width: 1; height: 12 * root.u }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.userName.length > 0 ? root.userName : "User"
            color: Theme.cFg
            font.family: root.fontFamily
            font.pixelSize: 27 * root.u
            font.weight: Font.Medium
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Session locked"
            color: Theme.cLabel2
            font.family: root.fontFamily
            font.pixelSize: 13 * root.u
        }

        Rectangle {
            id: passwordSurface
            width: parent.width
            height: 60 * root.u
            radius: 17 * root.u
            color: Theme.alpha(Theme.cSurface2, 0.74)
            border.width: Math.max(1, Preferences.bw(1))
            border.color: Theme.alpha(Theme.cLabel2, 0.34)
            clip: true

            TextInput {
                id: passwordInput
                anchors.fill: parent
                anchors.leftMargin: 22 * root.u
                anchors.rightMargin: 22 * root.u
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                color: Theme.cFg
                selectionColor: Theme.cOnWallAccent
                selectedTextColor: Theme.cBg
                font.family: Appearance.font
                font.pixelSize: 17 * root.u
                echoMode: TextInput.Password
                passwordCharacter: "●"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                enabled: !root.busy
                focus: true
                activeFocusOnPress: true
                onAccepted: root.submit()
                onTextEdited: root.failed = false
            }

            Text {
                anchors.centerIn: parent
                visible: passwordInput.text.length === 0
                text: root.busy ? "CHECKING PASSWORD" : "PASSWORD"
                color: Theme.cLabel2
                font.family: Appearance.font
                font.pixelSize: 11 * root.u
                font.letterSpacing: 1.5 * root.u
            }
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.failed
                  ? "Wrong password. Please try again."
                  : (root.busy ? "Verifying password…" : "Press Enter to unlock")
            color: root.failed ? Theme.cDanger : Theme.cLabel2
            font.family: root.fontFamily
            font.pixelSize: 12 * root.u
        }

        Rectangle {
            width: 150 * root.u
            height: 42 * root.u
            anchors.horizontalCenter: parent.horizontalCenter
            radius: 14 * root.u
            color: Theme.alpha(Theme.cOnWallAccent, 0.92)
            border.width: 1
            border.color: Theme.alpha(Theme.cOnWallAccent, 0.35)

            Text {
                anchors.centerIn: parent
                text: root.busy ? "VERIFYING" : "UNLOCK"
                color: Theme.cBg
                font.family: Appearance.font
                font.pixelSize: 11 * root.u
                font.weight: Font.DemiBold
                font.letterSpacing: 1.2 * root.u
            }

            MouseArea {
                anchors.fill: parent
                enabled: !root.busy
                cursorShape: Qt.PointingHandCursor
                onClicked: root.submit()
            }
        }
    }
}
