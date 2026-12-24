// FocusNotesPage.qml - jot something down and it lands in today's Obsidian note.
// Notes are appended as "- HH:MM text" to <vault>/<notesFolder>/YYYY-MM-DD.md (focusctl.py).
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
    id: page
    property bool active: false

    property string vaultName: ""
    property string notice: ""
    property bool noticeBad: false
    property var days: []          // [{date, items:[...]}] newest first

    function reload() {
        FocusState.run(["config"], d => { page.vaultName = d && d.ok ? (d.vaultName || "") : "" })
        FocusState.run(["note-list", "--limit", "5"], d => { page.days = d && d.ok ? d.notes : [] })
    }
    onActiveChanged: if (active) { reload(); Qt.callLater(() => input.forceActiveFocus()) }

    function add() {
        const t = input.text.trim()
        if (t === "") return
        FocusState.run(["note-add", t], d => {
            if (d && d.ok) {
                input.text = ""
                sent.restart()
                page.notice = "Added to " + d.vault + " · " + d.file.split("/").slice(-2).join("/")
                page.noticeBad = false
                page.reload()
            } else {
                page.notice = d && d.error ? d.error : "Could not save the note"
                page.noticeBad = true
            }
            noticeTimer.restart()
        })
    }
    // ---- entrance: parts rise in one after another each time the page is shown ----
    property real enter: 0
    function _e(lo) { return Math.max(0, Math.min(1, (enter - lo) / 0.55)) }
    onVisibleChanged: if (visible) { enter = 0; intro.restart() }
    NumberAnimation { id: intro; target: page; property: "enter"; from: 0; to: 1; running: true
                      duration: Motion.panel(720); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

    // a small "sent" bump on the card when a note is added
    SequentialAnimation {
        id: sent
        NumberAnimation { target: card; property: "scale"; to: 0.985; duration: Motion.panel(90) }
        NumberAnimation { target: card; property: "scale"; to: 1; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
    }
    Timer { id: noticeTimer; interval: 4000; onTriggered: page.notice = "" }

    Text {
        id: head
        anchors.top: parent.top
        opacity: page._e(0)
        text: Look.micro("Quick note  →  Obsidian")
        color: Look.inkFaint
        font.family: Appearance.font; font.pixelSize: Look.microSize; font.letterSpacing: Look.microSpacing
    }
    Text {
        anchors.top: parent.top
        anchors.right: parent.right
        width: Math.min(implicitWidth, parent.width * 0.5); elide: Text.ElideLeft
        text: page.vaultName !== "" ? "󰎚  " + page.vaultName : "no vault found"
        color: page.vaultName !== "" ? Look.inkDim : Theme.cDanger
        font.family: Appearance.font; font.pixelSize: 12
    }

    Rectangle {
        id: card
        anchors.top: head.bottom
        anchors.topMargin: 14
        anchors.left: parent.left; anchors.right: parent.right
        height: input.activeFocus || input.text !== "" ? 176 : 150     // grows while you write
        Behavior on height { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        opacity: page._e(0.12)
        transform: Translate { y: (1 - page._e(0.12)) * 14 }
        radius: Look.rInner
        color: Look.tonal
        border.width: input.activeFocus ? 2 : 0
        border.color: Look.accent
        Behavior on border.width { NumberAnimation { duration: Motion.panel(120) } }

        Flickable {
            anchors.fill: parent; anchors.margins: 16
            clip: true
            contentWidth: width; contentHeight: Math.max(height, input.paintedHeight + 4)
            boundsBehavior: Flickable.StopAtBounds
            TextEdit {
                id: input
                width: parent.width
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                color: Look.ink
                font.family: Appearance.font; font.pixelSize: 15
                selectionColor: Look.accent; selectedTextColor: Look.pillOnInk
                Keys.onPressed: event => {
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                        page.add(); event.accepted = true
                    }
                }
                Text {
                    visible: input.text === "" && !input.activeFocus
                    text: "Write a thought, a question, a thing to look up..."
                    color: Look.inkFaint; font: input.font
                }
                Text {
                    visible: input.text === "" && input.activeFocus
                    text: "Ctrl+Enter to add"
                    color: Look.inkFaint; font: input.font
                }
            }
        }
    }

    Row {
        id: actions
        anchors.top: card.bottom
        anchors.topMargin: 12
        spacing: 10
        opacity: page._e(0.25)
        transform: Translate { y: (1 - page._e(0.25)) * 12 }
        FocusButton { label: "Add to Obsidian"; glyph: "󰐕"; primary: true; size: 40; enabled: input.text.trim() !== ""; onClicked: page.add() }
        FocusButton { label: "Open Obsidian"; glyph: "󰈙"; size: 40; onClicked: FocusState.run(["note-open"], d => {}) }
        FocusButton {
            glyph: "󰆴"; size: 40; enabled: input.text !== ""; onClicked: input.text = ""
        }
    }
    Text {
        anchors.verticalCenter: actions.verticalCenter
        anchors.right: parent.right
        width: parent.width - actions.width - 16
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideMiddle
        text: page.notice
        opacity: page.notice === "" ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Motion.panel(220) } }
        color: page.noticeBad ? Theme.cDanger : Look.inkDim
        font.family: Appearance.font; font.pixelSize: 12
    }

    Text {
        id: listHead
        anchors.top: actions.bottom
        anchors.topMargin: 22
        text: Look.micro("Recent notes")
        color: Look.inkFaint
        font.family: Appearance.font; font.pixelSize: Look.microSize; font.letterSpacing: Look.microSpacing
    }
    ListView {
        anchors.top: listHead.bottom
        anchors.topMargin: 10
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        clip: true
        spacing: 4
        opacity: page._e(0.4)
        // rows slide in when the list loads or a note is added; neighbours glide to make room
        populate: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: Motion.panel(300) } }
        add: Transition {
            NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: Motion.panel(260) }
            NumberAnimation { properties: "x"; from: -16; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }
        displaced: Transition { NumberAnimation { properties: "y"; duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        model: {
            const out = []
            for (const d of page.days) {
                out.push({ header: true, text: d.date })
                for (let i = d.items.length - 1; i >= 0; i--) out.push({ header: false, text: d.items[i] })
            }
            return out
        }
        delegate: Item {
            required property var modelData
            width: ListView.view.width
            height: modelData.header ? 30 : Math.max(26, line.implicitHeight + 8)
            Text {
                visible: modelData.header
                anchors.bottom: parent.bottom
                text: modelData.text
                color: Look.accent
                font.family: Appearance.font; font.pixelSize: 11; font.letterSpacing: 1
            }
            Text {
                id: line
                visible: !modelData.header
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.text
                wrapMode: Text.WordWrap
                color: Look.ink
                font.family: Appearance.font; font.pixelSize: 13
            }
        }
        Text {
            visible: page.days.length === 0
            anchors.centerIn: parent
            text: "Nothing here yet. Your first note creates today's file."
            color: Look.inkFaint; font.family: Appearance.font; font.pixelSize: 12
        }
    }
}
