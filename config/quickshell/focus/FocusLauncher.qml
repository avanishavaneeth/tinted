import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

// Focus mode launcher: no bar, no Rofi. An app dial plus one search field that filters apps
// and falls back to a web search. Loaded only while Focus mode is on.
//   qs ipc call focus toggle | search | open | close
Scope {
    id: root

    property bool opened: false
    property bool windowVisible: false
    property string query: ""
    property int selected: 0

    // ---- app list ---------------------------------------------------------------------
    readonly property var favourites: ["firefox", "zen", "brave", "chrom", "kitty", "foot", "alacritty", "wezterm",
        "nautilus", "thunar", "dolphin", "code", "obsidian", "spotify", "discord", "telegram", "signal"]

    function allApps() {
        const list = []
        const vals = DesktopEntries.applications.values
        for (let i = 0; i < vals.length; i++) if (!vals[i].noDisplay) list.push(vals[i])
        return list
    }
    function rank(e) {
        const id = (e.id || "").toLowerCase()
        for (let i = 0; i < favourites.length; i++) if (id.indexOf(favourites[i]) >= 0) return i
        return 1000
    }
    function matches(q) {
        const apps = allApps()
        const s = q.trim().toLowerCase()
        let out
        if (s === "") {
            out = apps.sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name))
        } else {
            out = apps.map(a => {
                const n = a.name.toLowerCase()
                const k = n.indexOf(s)
                const extra = ((a.genericName || "") + " " + (a.keywords ? a.keywords.join(" ") : "")).toLowerCase().indexOf(s)
                return { a: a, score: n.startsWith(s) ? 0 : (k >= 0 ? 1 : (extra >= 0 ? 2 : 99)) }
            }).filter(x => x.score < 99).sort((x, y) => x.score - y.score || x.a.name.localeCompare(y.a.name)).map(x => x.a)
        }
        return out.slice(0, 7)
    }

    // ---- web search -------------------------------------------------------------------
    readonly property var bangs: ({ g: "https://www.google.com/search?q=", yt: "https://www.youtube.com/results?search_query=",
        w: "https://en.wikipedia.org/w/index.php?search=", gh: "https://github.com/search?q=",
        maps: "https://www.openstreetmap.org/search?query=", ddg: "https://duckduckgo.com/?q=" })
    function searchUrl(q) {
        const m = q.trim().match(/^(\w+)\s+(.+)$/)
        if (m && bangs[m[1].toLowerCase()]) return bangs[m[1].toLowerCase()] + encodeURIComponent(m[2])
        return "https://duckduckgo.com/?q=" + encodeURIComponent(q.trim())
    }
    readonly property bool looksLikeUrl: /^(https?:\/\/)?[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(query.trim())

    readonly property var results: {
        const apps = matches(query)
        const m = apps.map(a => ({ id: a.id, label: a.name, icon: a.icon ? Quickshell.iconPath(a.icon, true) : "", glyph: a.icon ? "" : "󰀻", entry: a }))
        if (query.trim() !== "")
            m.push({ id: "__web", label: looksLikeUrl ? "Open" : "Search web", glyph: looksLikeUrl ? "󰖟" : "󰍉", web: true })
        return m
    }

    function activate(i) {
        const r = results[i]
        if (!r) {
            if (query.trim() !== "") { runWeb() }
            return
        }
        if (r.web) { runWeb(); return }
        close()
        r.entry.execute()
    }
    function runWeb() {
        const q = query.trim()
        if (q === "") return
        close()
        const url = looksLikeUrl ? (/^https?:/.test(q) ? q : "https://" + q) : searchUrl(q)
        Quickshell.execDetached(["xdg-open", url])
    }

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: Motion.panel(root.opened ? 420 : 200)
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened ? Motion.decel : Motion.accel
        }
    }

    function open() { closeTimer.stop(); query = ""; selected = 0; windowVisible = true; opened = true }
    function close() { opened = false; closeTimer.restart() }
    function toggle() { if (opened) close(); else open() }

    Timer { id: closeTimer; interval: 260; onTriggered: root.windowVisible = false }
    Component.onCompleted: open()

    IpcHandler {
        target: "focus"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function search(): void { root.open() }
        function close(): void { root.close() }
    }

    PanelWindow {
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible && !ShellState.hubOpen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:focus"
        WlrLayershell.keyboardFocus: root.opened && !ShellState.hubOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            anchors.fill: parent

            // solid backdrop: this is the whole screen in Focus mode
            Rectangle {
                anchors.fill: parent
                color: Look.cardSolid
                opacity: 0.94 * root.reveal
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            Column {
                anchors.centerIn: parent
                spacing: 26
                opacity: Math.min(1, root.reveal * 1.6)
                scale: 0.94 + 0.06 * root.reveal

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Look.micro("Focus")
                    color: Look.inkFaint
                    font.family: Appearance.font
                    font.pixelSize: Look.microSize
                    font.letterSpacing: Look.microSpacing
                }

                RadialMenu {
                    id: wheel
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: 440
                    reveal: root.reveal
                    title: root.results.length && root.selected < root.results.length ? root.results[root.selected].label : "Nothing"
                    subtitle: root.query.trim() === "" ? "Apps" : "Enter to open"
                    model: root.results
                    selected: root.selected
                    onSelectedChanged: if (selected >= 0) root.selected = selected
                    onActivated: i => root.activate(i)
                }

                // search pill with an accent glow ring
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 460; height: 56
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: "transparent"
                        border.width: field.activeFocus ? 2 : 1
                        border.color: field.activeFocus ? Look.accent : Theme.alpha(Theme.cFg, 0.18)
                        Behavior on border.color { ColorAnimation { duration: Motion.panel(160) } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: height / 2
                        color: Look.tonal
                    }
                    Text {
                        id: glass
                        anchors.left: parent.left; anchors.leftMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰍉"
                        color: Look.inkDim
                        font.pixelSize: 18
                    }
                    TextInput {
                        id: field
                        anchors.left: glass.right; anchors.leftMargin: 12
                        anchors.right: parent.right; anchors.rightMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        color: Look.ink
                        font.family: Appearance.font
                        font.pixelSize: 16
                        clip: true
                        focus: root.opened
                        text: root.query
                        onTextChanged: { root.query = text; root.selected = 0 }
                        Text {
                            visible: field.text === ""
                            text: "Search apps or the web"
                            color: Look.inkFaint
                            font: field.font
                        }
                        Keys.onEscapePressed: root.close()
                        Keys.onReturnPressed: root.activate(root.selected)
                        Keys.onEnterPressed: root.activate(root.selected)
                        Keys.onLeftPressed: event => { if (root.results.length) root.selected = (root.selected + root.results.length - 1) % root.results.length; else event.accepted = false }
                        Keys.onRightPressed: event => { if (root.results.length) root.selected = (root.selected + 1) % root.results.length; else event.accepted = false }
                        Keys.onUpPressed: if (root.results.length) root.selected = (root.selected + root.results.length - 1) % root.results.length
                        Keys.onDownPressed: if (root.results.length) root.selected = (root.selected + 1) % root.results.length
                        Keys.onTabPressed: if (root.results.length) root.selected = (root.selected + 1) % root.results.length
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Look.micro("g · yt · w · gh  prefixes search a site")
                    color: Look.inkFaint
                    font.family: Appearance.font
                    font.pixelSize: Look.microSize
                    font.letterSpacing: Look.microSpacing
                }
            }
        }
    }
}
