// NotesWidget.qml - a sticky note you can type in.
//
//   Click          start typing (Esc to stop)       Colour dot   next colour (tonal / surface / amber)
// The text is saved in desktop-widgets.json next to the widget.
import Quickshell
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
    id: w
    property var host: null
    property int variant: 0
    property string src: ""
    signal variantEdited(int v)
    signal srcEdited(string s)
    readonly property bool typing: ta.activeFocus

    readonly property var paper: [
        M3.primaryContainer,
        M3.surfaceContainerHigh,
        Qt.tint(M3.surfaceContainerHigh, M3.a(Theme.cWarning, 0.35))
    ]
    readonly property color bg: paper[((variant % 3) + 3) % 3]

    // seed once from the saved text
    property bool seeded: false
    onSrcChanged: if (!seeded) { seeded = true; if (src !== ta.text) ta.text = src }

    Timer { id: saver; interval: 600; onTriggered: w.srcEdited(ta.text) }

    Rectangle {
        anchors.fill: parent
        radius: NothingStyle.corner
        color: w.bg
        Behavior on color { ColorAnimation { duration: Motion.widget(200) } }
    }
    // click on empty paper focuses the text
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onPressed: ta.forceActiveFocus()
    }

    Flickable {
        id: flick
        anchors { fill: parent; margins: 18; bottomMargin: 40 }
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, ta.paintedHeight + 8)
        boundsBehavior: Flickable.StopAtBounds
        function ensureVisible(r) {
            if (contentY >= r.y) contentY = r.y
            else if (contentY + height <= r.y + r.height) contentY = r.y + r.height - height
        }
        TextEdit {
            id: ta
            width: flick.width
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            font.family: M3.font; font.pixelSize: 15
            color: M3.primaryContainerText
            selectionColor: M3.primary
            selectedTextColor: M3.primaryText
            onTextChanged: { w.seeded = true; saver.restart() }
            onCursorRectangleChanged: flick.ensureVisible(cursorRectangle)
            Keys.onEscapePressed: ta.focus = false
        }
        Text {
            visible: ta.text.length === 0 && !ta.activeFocus
            text: "Write a note…"
            font.family: M3.font; font.pixelSize: 15
            color: NothingStyle.a(M3.primaryContainerText, 0.5)
        }
    }

    // colour dot
    Rectangle {
        id: dot
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 16; bottomMargin: 14 }
        width: 22; height: 22; radius: Theme.r(11)
        color: M3.primary
        border.width: Preferences.bw(2); border.color: NothingStyle.a(M3.primaryContainerText, 0.35)
        scale: dotArea.pressed ? 0.85 : (dotArea.containsMouse ? 1.2 : 1)
        Behavior on scale { NumberAnimation { duration: Motion.widget(260)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        MouseArea {
            id: dotArea
            anchors { fill: parent; margins: -4 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { w.variant = (w.variant + 1) % 3; w.variantEdited(w.variant) }
        }
    }
    Text {
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 18; bottomMargin: 16 }
        visible: ta.text.length > 0
        text: ta.text.trim().split(/\s+/).filter(function (s) { return s.length > 0 }).length + " words"
        font.family: M3.font; font.pixelSize: 11
        color: NothingStyle.a(M3.primaryContainerText, 0.55)
    }
}
