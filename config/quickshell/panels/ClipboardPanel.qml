import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import Quickshell.Widgets
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Scope {
    id: root

    // ── Hand-off with the other panels (PanelSwitcher + MorphReveal) ──
    // Opening this panel while another is open morphs that one into this one.
    onOpenedChanged: opened ? PanelSwitcher.open("clipboard") : PanelSwitcher.close("clipboard")
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "clipboard" && root.opened) root.opened = false }
    }

    property bool opened: false
    property string tab: "clip"          // clip | shots
    property string query: ""
    property int cursor: 0
    property var clipItems: []
    property var shotItems: []
    property string error: ""
    property bool confirmWipe: false
    property string kindFilter: "all"
    readonly property string helper: Quickshell.env("HOME") + "/.config/quickshell/scripts/clip-helper.py"
    readonly property var filteredClip: applyFilter(clipItems, query, kindFilter)
    readonly property var filteredShots: applyFilter(shotItems, query, "all")
    readonly property var view: tab === "clip" ? filteredClip : filteredShots
    readonly property int cols: tab === "clip" ? 1 : 3
    readonly property int textCount: clipItems.filter(it => it.kind !== "image").length
    readonly property int imageCount: clipItems.filter(it => it.kind === "image").length

    function isLink(it) {
        const t = String(it.text || "").trim()
        return /^(https?:\/\/|www\.)\S+$/.test(t)
    }
    function applyFilter(items, q, kind) {
        const s = q.trim().toLowerCase()
        return items.filter(it => {
            if (kind === "image" && it.kind !== "image") return false
            if (kind === "text" && it.kind === "image") return false
            if (kind === "link" && !isLink(it)) return false
            if (!s) return true
            const hay = ((it.text || "") + " " + (it.name || "") + " " + (it.date || "")).toLowerCase()
            if (hay.indexOf(s) >= 0) return true
            return it.kind === "image" && s.length >= 2 && "image picture photo screenshot".indexOf(s) >= 0
        })
    }
    function parse(out, err) {
        try { return JSON.parse(out) } catch (e) { return { ok: false, error: err || "Invalid helper response" } }
    }
    function open(t) {
        if (t) tab = t
        confirmWipe = false
        kindFilter = "all"
        query = ""
        cursor = 0
        error = ""
        opened = true
        reload()
    }
    function reload() {
        if (!clipLoader.running) clipLoader.running = true
        if (!shotLoader.running) shotLoader.running = true
    }
    function setTab(t) { tab = t; cursor = 0 }
    function nav(dx, dy) {
        const n = view.length
        if (n === 0) return
        let c = cursor + dx + dy * cols
        c = Math.max(0, Math.min(n - 1, c))
        cursor = c
        if (tab === "clip") list.positionViewAtIndex(c, ListView.Contain)
        else grid.positionViewAtIndex(c, GridView.Contain)
    }
    function activate() {
        const it = view[cursor]
        if (!it) return
        if (tab === "clip") {
            copier.command = ["python3", helper, "copy", it.id]
        } else {
            copier.command = ["sh", "-c",
                'case "$1" in *.jpg|*.jpeg) t=image/jpeg;; *.webp) t=image/webp;; *) t=image/png;; esac; ' +
                'wl-copy --type "$t" < "$1" >/dev/null 2>&1', "_", it.path]
        }
        copier.running = true
        opened = false
    }
    function deleteSelected() {
        if (tab !== "clip") return
        const it = view[cursor]
        if (!it) return
        deleteById(it.id)
    }
    function deleteById(id) {
        deleter.command = ["python3", helper, "delete", id]
        deleter.running = true
        clipItems = clipItems.filter(x => x.id !== id)
        cursor = Math.max(0, Math.min(cursor, view.length - 1))
    }
    // Two clicks to wipe the history: the first arms it for 3 seconds.
    function wipeAll() {
        if (!confirmWipe) { confirmWipe = true; wipeTimer.restart(); return }
        confirmWipe = false
        wipeTimer.stop()
        deleter.command = ["python3", helper, "wipe"]
        deleter.running = true
        clipItems = []
    }
    Timer { id: wipeTimer; interval: 3000; onTriggered: root.confirmWipe = false }

    // A small icon for what the entry holds.
    function hexColor(it) {
        const t = String(it.text || "").trim()
        return /^#[0-9a-fA-F]{6}$/.test(t) ? t : ""
    }
    function glyphFor(it) {
        if (it.kind === "image") return "󰋩"
        const t = String(it.text || "").trim()
        if (/^(https?:\/\/|www\.)\S+$/.test(t)) return "󰖟"
        if (/^[\w.+-]+@[\w-]+\.[\w.]+$/.test(t)) return "󰇮"
        if (hexColor(it) !== "") return "󰏘"
        if (t.indexOf("\n") >= 0 || /[{};=<>]/.test(t)) return "󰅩"
        return "󰆏"
    }

    IpcHandler {
        target: "clipboard"
        function toggle() { if (root.opened) root.opened = false; else root.open("clip") }
        function open() { root.open("clip") }
        function shots() { root.open("shots") }
        function close() { root.opened = false }
    }

    // ── Keep the history filled: watch the clipboard (needs cliphist + wl-clipboard) ──
    Process { id: textWatch; command: ["wl-paste", "--type", "text", "--watch", "cliphist", "store"]
              running: true; onExited: watchdog.restart() }
    Process { id: imageWatch; command: ["wl-paste", "--type", "image", "--watch", "cliphist", "store"]
              running: true; onExited: watchdog.restart() }
    Timer { id: watchdog; interval: 3000
            onTriggered: { if (!textWatch.running) textWatch.running = true
                           if (!imageWatch.running) imageWatch.running = true } }

    Process { id: copier }
    Process { id: deleter }
    Process {
        id: clipLoader
        command: ["python3", root.helper, "list"]
        stdout: StdioCollector { id: clipOut }
        stderr: StdioCollector { id: clipErr }
        onExited: {
            const r = root.parse(clipOut.text, clipErr.text)
            if (r.ok) { root.clipItems = r.items; root.error = "" }
            else root.error = String(r.error).split("\n")[0]
            root.cursor = Math.min(root.cursor, Math.max(0, root.view.length - 1))
        }
    }
    Process {
        id: shotLoader
        command: ["python3", root.helper, "shots"]
        stdout: StdioCollector { id: shotOut }
        stderr: StdioCollector { id: shotErr }
        onExited: {
            const r = root.parse(shotOut.text, shotErr.text)
            if (r.ok) root.shotItems = r.items
        }
    }

    PanelWindow {
        id: panel
        visible: root.opened || morph.t > 0
        // Fullscreen + input mask: the panel can morph to/from anywhere on screen,
        // while clicks outside it still reach the windows below.
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.opened ? bodySlot : null }
        color: "transparent"
        WlrLayershell.namespace: "quickshell:clipboard"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Connections {
            target: root
            function onOpenedChanged() {
                if (root.opened) { search.text = ""; focusTimer.restart() }
            }
        }
        Timer { id: focusTimer; interval: 60; onTriggered: search.forceActiveFocus() }

        // Where the panel sits: centred on screen.
        Item {
            id: bodySlot
            x: BarSettings.slide ? parent.width - width : (parent.width - width) / 2
            y: (parent.height - height) / 2
            width: 700
            height: 560
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "clipboard"
            slideFrom: "right"
            fromBar: BarSettings.style === "island"   // compact bar: spawn from the pill
            shown: root.opened
            originItem: bodySlot
            screenName: panel.screen ? panel.screen.name : ""
            openScaleX: 0.95
            openScaleY: 0.95
            openY: !BarSettings.slide ? 12 : BarSettings.slideEdge === "bottom" ? 26 : -26

        SlideSurface { target: body; edge: "right" }

        G2Rect {
            id: body
            x: bodySlot.x
            y: bodySlot.y
            width: bodySlot.width
            height: bodySlot.height
            radius: Theme.r(28)
            color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
            border.width: BarSettings.slide ? 0 : Preferences.bw(Surface.borderWidth)
            border.color: Surface.border
            clip: true

            Text {
                anchors { bottom: parent.bottom; bottomMargin: 16; horizontalCenter: parent.horizontalCenter }
                text: root.tab === "clip"
                    ? "\u2191\u2193 choose   \u00b7   Enter copy   \u00b7   Ctrl+D delete   \u00b7   Tab switch"
                    : "\u2190\u2191\u2192\u2193 choose   \u00b7   Enter copy image   \u00b7   Tab switch"
                color: Colors.label2
                opacity: 0.6
                font.family: Appearance.font; font.pixelSize: 11
            }

            // ── tabs ──
            G2Rect {
                id: seg
                x: 26; y: 22
                width: 252; height: 44; radius: Theme.r(22)
                color: Colors.surface2
                G2Rect {
                    width: 120; height: 36; radius: Theme.r(18); y: 4
                    x: root.tab === "clip" ? 4 : 128
                    color: Colors.wallAccent
                    Behavior on x { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                }
                Text {
                    x: 4; width: 120; height: 44
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    text: "Clipboard"; font.family: Appearance.font; font.pixelSize: 13; font.bold: true
                    color: root.tab === "clip" ? Colors.bg : Colors.fg
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setTab("clip") }
                }
                Text {
                    x: 128; width: 120; height: 44
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    text: "Screenshots"; font.family: Appearance.font; font.pixelSize: 13; font.bold: true
                    color: root.tab === "shots" ? Colors.bg : Colors.fg
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setTab("shots") }
                }
            }

            Text {
                anchors { right: parent.right; rightMargin: 30; verticalCenter: seg.verticalCenter }
                visible: root.tab === "clip" && root.clipItems.length > 0
                text: root.confirmWipe ? "Sure? click again" : "Clear all"
                color: root.confirmWipe ? "#e5484d" : Colors.label2
                Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                font.family: Appearance.font; font.pixelSize: 12
                MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor
                            onClicked: root.wipeAll() }
            }

            // ── search ──
            G2Rect {
                id: searchBox
                anchors { top: seg.bottom; topMargin: 14; left: parent.left; right: parent.right
                          leftMargin: 26; rightMargin: 26 }
                height: 48; radius: Theme.r(24)
                color: Colors.surface2
                TextField {
                    id: search
                    anchors.fill: parent
                    leftPadding: 20; rightPadding: 64
                    verticalAlignment: TextInput.AlignVCenter
                    placeholderText: root.tab === "clip" ? "Search clipboard…" : "Search screenshots by date or name…"
                    placeholderTextColor: Colors.label2
                    color: Colors.fg
                    font.family: Appearance.font; font.pixelSize: 14
                    background: Item {}
                    onTextChanged: { root.query = text; root.cursor = 0 }
                    Keys.onPressed: (e) => {
                        if (e.key === Qt.Key_Down) { root.nav(0, 1); e.accepted = true }
                        else if (e.key === Qt.Key_Up) { root.nav(0, -1); e.accepted = true }
                        else if (e.key === Qt.Key_Right && root.tab === "shots" && text.length === 0) { root.nav(1, 0); e.accepted = true }
                        else if (e.key === Qt.Key_Left && root.tab === "shots" && text.length === 0) { root.nav(-1, 0); e.accepted = true }
                        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { root.activate(); e.accepted = true }
                        else if (e.key === Qt.Key_D && (e.modifiers & Qt.ControlModifier)) { root.deleteSelected(); e.accepted = true }
                        else if (e.key === Qt.Key_Tab) { root.setTab(root.tab === "clip" ? "shots" : "clip"); e.accepted = true }
                        else if (e.key === Qt.Key_Escape) { root.opened = false; e.accepted = true }
                    }
                }
            }

            Text {
                anchors { verticalCenter: searchBox.verticalCenter; right: searchBox.right; rightMargin: 22 }
                text: search.text.length > 0 ? "\u2715" : root.view.length
                color: Colors.label2
                opacity: search.text.length > 0 ? 1 : 0.6
                font.family: Appearance.font; font.pixelSize: 12
                MouseArea { anchors.fill: parent; anchors.margins: -8; enabled: search.text.length > 0
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { search.text = ""; search.forceActiveFocus() } }
            }

            Row {
                id: kindChips
                anchors { top: searchBox.bottom; topMargin: 10; left: parent.left; leftMargin: 26 }
                spacing: 8
                visible: root.tab === "clip"
                height: visible ? 28 : 0
                Repeater {
                    model: [
                        { id: "all", label: "All" },
                        { id: "text", label: "Text" },
                        { id: "image", label: "Images" },
                        { id: "link", label: "Links" }
                    ]
                    delegate: G2Rect {
                        required property var modelData
                        width: chipLabel.implicitWidth + 18
                        height: 26
                        radius: Theme.r(13)
                        color: root.kindFilter === modelData.id ? Colors.wallAccent : Colors.surface2
                        Text {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: modelData.label + (modelData.id === "all" ? ""
                                : modelData.id === "image" ? " · " + root.imageCount
                                : modelData.id === "text" ? " · " + root.textCount : "")
                            color: root.kindFilter === modelData.id ? Colors.bg : Colors.label2
                            font.family: Appearance.font
                            font.pixelSize: 11
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { root.kindFilter = modelData.id; root.cursor = 0 }
                        }
                    }
                }
            }

            // ── results ──
            Item {
                id: content
                anchors { top: searchBox.bottom; topMargin: root.tab === "clip" ? 44 : 14; left: parent.left; right: parent.right
                          bottom: parent.bottom; leftMargin: 20; rightMargin: 20; bottomMargin: 44 }

                ListView {
                    id: list
                    anchors.fill: parent
                    visible: root.tab === "clip"
                    clip: true
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    model: ScriptModel { values: root.filteredClip; objectProp: "id" }
                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0; duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                            NumberAnimation { property: "x"; to: 60; duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
                        }
                    }
                    displaced: Transition { NumberAnimation { properties: "y"; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    delegate: G2Rect {
                        id: clipRow
                        required property var modelData
                        required property int index
                        width: list.width
                        height: modelData.kind === "image" ? 112 : 56
                        radius: Theme.r(22)
                        color: root.cursor === index ? Colors.surface2 : "transparent"
                        scale: rowArea.pressed ? 0.985 : 1
                        Behavior on color { ColorAnimation { duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                        // kind icon (a colour dot when the text is a hex colour)
                        G2Rect {
                            visible: clipRow.modelData.kind !== "image"
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            width: 32; height: 32; radius: Theme.r(16)
                            color: root.hexColor(clipRow.modelData) !== "" ? root.hexColor(clipRow.modelData)
                                : (root.cursor === clipRow.index ? Colors.wallAccent : Colors.surface2)
                            Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Text {
                                anchors.centerIn: parent
                                visible: root.hexColor(clipRow.modelData) === ""
                                text: root.glyphFor(clipRow.modelData)
                                color: root.cursor === clipRow.index ? Colors.bg : Colors.label2
                                font.family: Appearance.font; font.pixelSize: 15
                            }
                        }

                        Image {
                            visible: modelData.kind === "image"
                            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                            height: parent.height - 20
                            width: 170
                            source: modelData.kind === "image" ? "file://" + modelData.path : ""
                            fillMode: Image.PreserveAspectFit
                            horizontalAlignment: Image.AlignLeft
                            sourceSize.height: 220
                            asynchronous: true
                        }
                        Text {
                            anchors { verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: 54
                                      left: parent.left; leftMargin: modelData.kind === "image" ? 200 : 60 }
                            text: modelData.text
                            color: modelData.kind === "image" ? Colors.label2 : Colors.fg
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                            font.family: Appearance.font; font.pixelSize: 13
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: root.cursor = index
                            onClicked: { root.cursor = index; root.activate() }
                        }
                        Text {
                            anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                            text: "✕"
                            color: Colors.label2
                            opacity: root.cursor === index ? 1 : 0
                            font.pixelSize: 14
                            MouseArea { anchors.fill: parent; anchors.margins: -10; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.deleteById(modelData.id) }
                        }
                    }
                }

                GridView {
                    id: grid
                    anchors.fill: parent
                    visible: root.tab === "shots"
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    cellWidth: width / 3
                    cellHeight: 156
                    model: ScriptModel { values: root.filteredShots; objectProp: "path" }
                    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    displaced: Transition { NumberAnimation { properties: "x,y"; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: grid.cellWidth
                        height: grid.cellHeight
                        G2Rect {
                            anchors.fill: parent
                            anchors.margins: 5
                            radius: Theme.r(20)
                            color: root.cursor === index ? Colors.surface2 : "transparent"
                            scale: root.cursor === index ? 1.03 : 1
                            Behavior on color { ColorAnimation { duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            G2ClipRect {
                                anchors { top: parent.top; left: parent.left; right: parent.right
                                          margins: 8 }
                                height: 108
                                radius: Theme.r(14)
                                color: Colors.surface2
                                Image {
                                    anchors.fill: parent
                                    source: "file://" + modelData.path
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 360
                                    asynchronous: true
                                    opacity: status === Image.Ready ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                }
                            }
                            Text {
                                anchors { bottom: parent.bottom; bottomMargin: 8; horizontalCenter: parent.horizontalCenter }
                                text: modelData.date
                                color: Colors.label2
                                font.family: Appearance.font; font.pixelSize: 11
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: root.cursor = index
                                onClicked: { root.cursor = index; root.activate() }
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.view.length === 0
                    color: Colors.label2
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width - 60
                    wrapMode: Text.Wrap
                    font.family: Appearance.font; font.pixelSize: 13
                    text: root.error ? root.error
                        : root.query ? "No matches"
                        : root.tab === "clip" ? "Nothing copied yet"
                        : "No screenshots yet — press your screenshot key"
                }
            }
        }
        }
        Shortcut { sequence: "Escape"; onActivated: root.opened = false }
    }
}
