// FocusFilesPage.qml - one search pill for your documents (name, optionally text inside) and the
// web, plus Recent and Browse views of the folders in focus.json "documents" (default ~/Documents).
// Web: type "yt lecture", "g topic", "w term", "gh repo" to search a site; anything else uses DuckDuckGo.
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
    id: page
    property bool active: false

    property string view: "recent"        // recent | browse
    property var items: []
    property string folder: ""
    property string parentFolder: ""
    property string error: ""
    property bool inText: false
    property bool searching: false
    readonly property string q: field.text.trim()

    readonly property var bangs: ({ g: "https://www.google.com/search?q=", yt: "https://www.youtube.com/results?search_query=",
        w: "https://en.wikipedia.org/w/index.php?search=", gh: "https://github.com/search?q=", ddg: "https://duckduckgo.com/?q=" })
    function webUrl(text) {
        const m = text.match(/^(\w+)\s+(.+)$/)
        if (m && bangs[m[1].toLowerCase()]) return bangs[m[1].toLowerCase()] + encodeURIComponent(m[2])
        return "https://duckduckgo.com/?q=" + encodeURIComponent(text)
    }
    function web() { if (q !== "") Quickshell.execDetached(["xdg-open", webUrl(q)]) }

    function take(d) {
        searching = false
        if (d && d.ok) { error = ""; items = d.items; if (d.path !== undefined) { folder = d.path; parentFolder = d.parent } }
        else { error = d && d.error ? d.error : "Could not read files"; items = [] }
    }
    function load() {
        if (q !== "") {
            searching = true
            FocusState.run(inText ? ["search", q, "--content"] : ["search", q], d => page.take(d))
        } else if (view === "recent") {
            FocusState.run(["recent", "--limit", "14"], d => page.take(d))
        } else {
            FocusState.run(folder !== "" ? ["ls", folder] : ["ls"], d => page.take(d))
        }
    }
    function openItem(it) {
        if (it.dir && q === "") { view = "browse"; folder = it.path; load() }
        else FocusState.run(["open", it.path], d => { if (!d || !d.ok) page.error = d && d.error ? d.error : "Could not open" })
    }
    onActiveChanged: if (active) { load(); Qt.callLater(() => field.forceActiveFocus()) }
    onViewChanged: if (active && q === "") load()
    onInTextChanged: if (q !== "") load()
    Timer { id: debounce; interval: 260; onTriggered: page.load() }

    function glyph(it) {
        if (it.dir) return "󰉋"
        const e = it.ext
        if (e === "pdf") return "󰈦"
        if (e === "md" || e === "txt" || e === "org") return "󰈙"
        if (e === "png" || e === "jpg" || e === "jpeg" || e === "webp" || e === "svg") return "󰋩"
        if (e === "doc" || e === "docx" || e === "odt") return "󰈬"
        if (e === "ppt" || e === "pptx" || e === "odp") return "󰈧"
        if (e === "xls" || e === "xlsx" || e === "csv" || e === "ods") return "󰈛"
        if (e === "zip" || e === "gz" || e === "xz" || e === "tar") return "󰗄"
        return "󰈔"
    }
    function size(b) {
        if (b < 1024) return b + " B"
        if (b < 1048576) return Math.round(b / 1024) + " KB"
        return (b / 1048576).toFixed(1) + " MB"
    }
    function ago(iso) {
        const d = new Date(iso), diff = (Date.now() - d.getTime()) / 60000
        if (diff < 60) return Math.max(1, Math.round(diff)) + " min ago"
        if (diff < 1440) return Math.round(diff / 60) + " h ago"
        if (diff < 10080) return Math.round(diff / 1440) + " d ago"
        return Qt.formatDate(d, "d MMM yyyy")
    }

    // ---- search pill -------------------------------------------------------------------
    Item {
        id: bar
        anchors.top: parent.top
        anchors.left: parent.left; anchors.right: parent.right
        height: 48
        Rectangle {
            anchors.fill: parent; radius: height / 2; color: "transparent"
            border.width: field.activeFocus ? 2 : 1
            border.color: field.activeFocus ? Look.accent : Theme.alpha(Theme.cFg, 0.18)
            Behavior on border.color { ColorAnimation { duration: Motion.panel(160) } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: 3; radius: height / 2; color: Look.tonal }
        Text {
            id: lens
            anchors.left: parent.left; anchors.leftMargin: 20; anchors.verticalCenter: parent.verticalCenter
            text: "󰍉"; color: Look.inkDim; font.pixelSize: 17
        }
        TextInput {
            id: field
            anchors.left: lens.right; anchors.leftMargin: 12
            anchors.right: chips.left; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            color: Look.ink; font.family: Appearance.font; font.pixelSize: 15; clip: true
            onTextChanged: debounce.restart()
            Keys.onReturnPressed: event => { if (event.modifiers & Qt.ControlModifier) page.web(); else if (page.items.length > 0 && page.q !== "") page.openItem(page.items[0]); else page.web() }
            Keys.onEnterPressed: event => { if (page.items.length > 0 && page.q !== "") page.openItem(page.items[0]); else page.web() }
            Text {
                visible: field.text === ""
                text: "Search your files or the web"
                color: Look.inkFaint; font: field.font
            }
        }
        Row {
            id: chips
            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            FocusButton { label: "In text"; size: 32; selected: page.inText; onClicked: page.inText = !page.inText }
            FocusButton { glyph: "󰖟"; size: 32; fontSize: 15; enabled: page.q !== ""; onClicked: page.web() }
        }
    }

    // ---- view switch + location ----------------------------------------------------------
    Row {
        id: tabs
        anchors.top: bar.bottom; anchors.topMargin: 14
        spacing: 8
        FocusButton { label: "Recent"; size: 32; selected: page.view === "recent" && page.q === ""; onClicked: { page.view = "recent"; field.text = "" } }
        FocusButton { label: "Browse"; size: 32; selected: page.view === "browse" && page.q === ""; onClicked: { page.view = "browse"; field.text = ""; page.load() } }
        FocusButton {
            visible: page.view === "browse" && page.q === "" && page.parentFolder !== ""
            glyph: "󰁍"; size: 32; onClicked: { page.folder = page.parentFolder; page.load() }
        }
    }
    Text {
        anchors.verticalCenter: tabs.verticalCenter
        anchors.right: parent.right
        width: parent.width - tabs.width - 20
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideLeft
        clip: true
        text: page.q !== "" ? (page.searching ? "Searching..." : page.items.length + " found")
              : (page.view === "browse" ? page.folder.replace(Quickshell.env("HOME"), "~") : "Latest changes in your documents")
        color: Look.inkFaint
        font.family: Appearance.font; font.pixelSize: 11
    }

    ListView {
        id: list
        anchors.top: tabs.bottom; anchors.topMargin: 12
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        clip: true
        spacing: 3
        model: page.items
        boundsBehavior: Flickable.StopAtBounds
        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view.width
            height: modelData.snippet ? 58 : 44
            radius: Look.rChip
            color: ma.containsMouse ? Look.tonal : "transparent"
            Behavior on color { ColorAnimation { duration: Motion.panel(100) } }
            Text {
                id: ic
                anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter
                text: page.glyph(row.modelData)
                color: row.modelData.dir ? Look.accent : Look.inkDim
                font.pixelSize: 19
            }
            Column {
                anchors.left: ic.right; anchors.leftMargin: 14
                anchors.right: meta.left; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width; elide: Text.ElideMiddle
                    text: row.modelData.name; color: Look.ink
                    font.family: Appearance.font; font.pixelSize: 13
                }
                Text {
                    visible: !!row.modelData.snippet
                    width: parent.width; elide: Text.ElideRight
                    text: "line " + row.modelData.line + "  " + row.modelData.snippet
                    color: Look.inkFaint; font.family: Appearance.font; font.pixelSize: 11
                }
            }
            Text {
                id: meta
                anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.dir ? page.ago(row.modelData.modified) : page.size(row.modelData.size) + "  ·  " + page.ago(row.modelData.modified)
                color: Look.inkFaint; font.family: Appearance.font; font.pixelSize: 11
            }
            MouseArea {
                id: ma
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: page.openItem(row.modelData)
            }
        }
        Text {
            visible: page.items.length === 0 && !page.searching
            anchors.centerIn: parent
            width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: page.error !== "" ? page.error
                : (page.q !== "" ? "No file matches. Press Enter to search the web instead." : "Nothing here.")
            color: page.error !== "" ? Theme.cDanger : Look.inkFaint
            font.family: Appearance.font; font.pixelSize: 12
        }
    }
}
