import QtQuick 2.15
import QtQuick.Layouts 1.15
import QtQuick.Controls 2.15
import SddmComponents 2.0

Rectangle {
    id: root
    width: Screen.width
    height: Screen.height
    color: palette.bg

    // Palette: synced file first, then theme.conf fallbacks.
    ThemePalette { id: syncedPalette }
    QtObject {
        id: palette
        property color bg: (config.backgroundFill || syncedPalette.bg)
        property color fg: (config.fg || syncedPalette.fg)
        property color ink: (config.accent || syncedPalette.ink)
        property color inkText: syncedPalette.inkText
        property color glass: syncedPalette.glass
        property color muted: syncedPalette.muted
        property color pill: syncedPalette.pill
        property color pillText: syncedPalette.pillText
        property color fieldColor: syncedPalette.fieldColor
        property color errorColor: syncedPalette.errorColor
        property string fontFamily: config.fontFamily || "Sans Serif"
    }

    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property string statusMessage: ""
    property bool statusError: false

    TextConstants { id: textConstants }

    Connections {
        target: sddm
        function onLoginSucceeded() {
            statusError = false
            statusMessage = ""
        }
        function onLoginFailed() {
            statusError = true
            statusMessage = textConstants.loginFailed || "Login failed. Please try again."
            passwordField.text = ""
            passwordField.forceActiveFocus()
        }
        function onInformationMessage(message) {
            statusError = false
            statusMessage = message
        }
    }

    Image {
        id: wall
        anchors.fill: parent
        source: config.wallpaper || "assets/wallpaper.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: status === Image.Ready
    }
    Rectangle {
        anchors.fill: parent
        color: palette.bg
        opacity: wall.status === Image.Ready ? 0.28 : 1.0
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0,0,0,0.10) }
            GradientStop { position: 1.0; color: Qt.rgba(0,0,0,0.35) }
        }
    }

    // Clock
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.round(parent.height * 0.10)
        spacing: 6
        visible: config.showClock !== "false"

        Text {
            id: clockText
            anchors.horizontalCenter: parent.horizontalCenter
            color: palette.fg
            font.family: palette.fontFamily
            font.pixelSize: Math.max(42, Math.round(root.height * 0.075))
            font.weight: Font.Light
            text: Qt.formatTime(new Date(), config.timeFormat || "h:mm AP")
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            color: Qt.rgba(palette.fg.r, palette.fg.g, palette.fg.b, 0.82)
            font.family: palette.fontFamily
            font.pixelSize: Math.max(14, Math.round(root.height * 0.018))
            text: Qt.formatDate(new Date(), config.dateFormat || "dddd, MMMM d")
            visible: config.showDate !== "false"
        }
    }

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: clockText.text = Qt.formatTime(new Date(), config.timeFormat || "h:mm AP")
    }

    // Login card
    Rectangle {
        id: card
        width: Math.min(460, root.width - 48)
        height: contentCol.implicitHeight + 48
        radius: 28
        color: Qt.rgba(palette.glass.r, palette.glass.g, palette.glass.b, 0.82)
        border.color: Qt.rgba(palette.fg.r, palette.fg.g, palette.fg.b, 0.10)
        border.width: 0
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Math.round(root.height * 0.04)

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: 24
            spacing: 14

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: sddm.hostName || "Daylight"
                color: palette.fg
                font.family: palette.fontFamily
                font.pixelSize: 22
                font.weight: Font.DemiBold
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Sign in"
                color: palette.muted
                font.family: palette.fontFamily
                font.pixelSize: 13
            }

            // User
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: textConstants.userName || "User"; color: palette.muted; font.family: palette.fontFamily; font.pixelSize: 12 }
                ComboBox {
                    id: userField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    model: userModel
                    textRole: "name"
                    currentIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
                    editable: true
                    onAccepted: passwordField.forceActiveFocus()
                }
            }

            // Password
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: textConstants.password || "Password"; color: palette.muted; font.family: palette.fontFamily; font.pixelSize: 12 }
                TextField {
                    id: passwordField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    echoMode: TextInput.Password
                    placeholderText: textConstants.password || "Password"
                    font.family: palette.fontFamily
                    color: palette.pillText
                    background: Rectangle {
                        radius: 12
                        color: palette.fieldColor
                        border.color: passwordField.activeFocus ? palette.ink : Qt.rgba(palette.muted.r, palette.muted.g, palette.muted.b, 0.25)
                        border.width: 0
                    }
                    Keys.onReturnPressed: login()
                    Keys.onEnterPressed: login()
                    Component.onCompleted: forceActiveFocus()
                }
            }

            // Session + keyboard row
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text { text: textConstants.session || "Session"; color: palette.muted; font.family: palette.fontFamily; font.pixelSize: 12 }
                    ComboBox {
                        id: sessionBox
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        model: sessionModel
                        textRole: "name"
                        currentIndex: root.sessionIndex
                        onCurrentIndexChanged: root.sessionIndex = currentIndex
                    }
                }

                ColumnLayout {
                    Layout.preferredWidth: 140
                    spacing: 6
                    Text { text: "Keyboard"; color: palette.muted; font.family: palette.fontFamily; font.pixelSize: 12 }
                    ComboBox {
                        id: layoutBox
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        model: keyboard.layouts
                        currentIndex: keyboard.currentLayout
                        onActivated: keyboard.currentLayout = currentIndex
                        visible: keyboard.layouts && keyboard.layouts.length > 0
                    }
                    Text {
                        visible: !(keyboard.layouts && keyboard.layouts.length > 0)
                        text: keyboard.layouts && keyboard.layouts.length ? "" : "Default"
                        color: palette.muted
                        font.family: palette.fontFamily
                        font.pixelSize: 12
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: statusMessage.length > 0
                text: statusMessage
                color: statusError ? palette.errorColor : palette.muted
                wrapMode: Text.WordWrap
                font.family: palette.fontFamily
                font.pixelSize: 12
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 10

                Button {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    text: textConstants.login || "Sign in"
                    onClicked: login()
                    background: Rectangle { radius: 12; color: palette.ink }
                    contentItem: Text {
                        text: parent.text; color: palette.inkText
                        font.family: palette.fontFamily; font.pixelSize: 14; font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    // Power controls
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 10

        PowerButton { label: "Sleep"; visible: sddm.canSuspend; onClicked: sddm.suspend() }
        PowerButton { label: "Reboot"; visible: sddm.canReboot; onClicked: sddm.reboot() }
        PowerButton { label: "Shutdown"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
    }

    // Small helper hint
    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 24
        text: "Daylight"
        color: Qt.rgba(palette.fg.r, palette.fg.g, palette.fg.b, 0.35)
        font.family: palette.fontFamily
        font.pixelSize: 11
    }

    component PowerButton: Rectangle {
        id: pbtn
        property string label: ""
        signal clicked()
        width: labelText.implicitWidth + 24
        height: 36
        radius: 10
        color: ma.containsMouse ? Qt.rgba(palette.pill.r, palette.pill.g, palette.pill.b, 0.95) : Qt.rgba(palette.pill.r, palette.pill.g, palette.pill.b, 0.65)
        border.color: Qt.rgba(palette.fg.r, palette.fg.g, palette.fg.b, 0.10)
        Text { id: labelText; anchors.centerIn: parent; text: pbtn.label; color: palette.pillText; font.family: palette.fontFamily; font.pixelSize: 12 }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: pbtn.clicked() }
    }

    function login() {
        statusError = false
        statusMessage = "Signing in..."
        var user = userField.editText !== "" ? userField.editText : userField.currentText
        sddm.login(user, passwordField.text, root.sessionIndex)
    }
}
