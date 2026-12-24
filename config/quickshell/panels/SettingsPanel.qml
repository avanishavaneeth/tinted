// SettingsPanel.qml - the settings menu.
//
//   qs ipc call settings toggle          (Super+comma)
//   qs ipc call settings page hyprland   (shell | bar | appearance | hyprland | services | controls | keybinds)
//
// Pure UI: every change is a call into RiceSettings, which updates what you see at once and
// then confirms through scripts/ricectl.py in the background.
// Keys: Esc closes (clears the search first) | 1-7 or Up/Down switch page | / or Ctrl+F searches.
// Same window recipe as PowerMenu.qml (fullscreen overlay, Exclusive keyboard while open).
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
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

    property bool opened: false
    property bool windowVisible: false
    property int page: 0

    // Grouped like a modern settings app (sidebar sections + pages).
    // `words` makes the search find a page by what is on it, not just by its name.
    readonly property var pages: [
        // ---- Look ----
        { id: "appearance", label: "Appearance", glyph: "󰏘", group: "Look",
          sub: "Colours, corner shape, Slide, animation speed and widget sizes.",
          words: "slide animation speed motion reduce widget sizes logo colour color theme wallpaper matugen shape corners rounding rofi sharp soft" },
        { id: "matugen",    label: "Matugen",    glyph: "󰸱", group: "Look",
          sub: "Pick how the wallpaper's colours become your theme.",
          words: "matugen scheme colour style vibrant spicy expressive fruity rainbow neutral mono monochrome fidelity content tonal wallpaper theme" },
        { id: "glass",      label: "Transparency & Effects", glyph: "󰂵", group: "Look",
          sub: "Panel transparency, blur and shadows for Quickshell menus.",
          words: "opacity transparency transparent blur shadow shadows frosted solid translucent panel menu" },
        // ---- Desktop ----
        { id: "bar",        label: "Bar",        glyph: "󰍜", group: "Desktop",
          sub: "Position, style, and clock format.",
          words: "bar top bottom left right style spacious compact blur colour waybar remove uninstall battery clock 12 24 hour" },
        { id: "weather",    label: "Weather",    glyph: "󰖐", group: "Desktop",
          sub: "Show weather in the bar and clock drawer, units, provider and API key.",
          words: "weather temperature celsius fahrenheit forecast location latitude longitude api key open-meteo openweathermap weatherapi" },
        { id: "shell",      label: "Modes & panels", glyph: "󰕮", group: "Desktop",
          sub: "Do Not Disturb and Focus modes, and which panels and widgets the shell loads.",
          words: "mode do not disturb dnd focus hub panels widgets components stage clock music clipboard notifications screenshot power menu" },
        // ---- System ----
        { id: "hyprland",   label: "Hyprland",   glyph: "󰍹", group: "System",
          sub: "Window layout, borders, opacity and effects. Changes apply live.",
          words: "border size gaps rounding opacity blur shadow animations dim resize layout windows" },
        { id: "controls",   label: "Controls",   glyph: "󰘮", group: "System",
          sub: "Brightness, volume and mute, live from your hardware.",
          words: "brightness volume mute microphone sound display" },
        { id: "keybinds",   label: "Keybinds",   glyph: "󰌌", group: "System",
          sub: "Every Hyprland shortcut. Edit a combo and it is saved and reloaded.",
          words: "keyboard shortcuts bindings hotkeys" },
        { id: "services",   label: "Services",   glyph: "󰒓", group: "System",
          sub: "Background helpers that start with your session.",
          words: "swayosd hyprsunset polkit sddm login background" },
        { id: "display",    label: "Display",    glyph: "󰍹", group: "System",
          sub: "Monitor resolution, refresh rate and scale (applies via Hyprland).",
          words: "monitor display resolution refresh rate scale screen output hdmi dp" }
    ]
    property string searchText: ""
    readonly property var filteredPages: {
        const q = searchText.trim().toLowerCase()
        if (!q) return pages
        return pages.filter(p => p.label.toLowerCase().indexOf(q) >= 0
                              || p.id.indexOf(q) >= 0
                              || p.words.indexOf(q) >= 0)
    }
    readonly property var pageGroups: {
        const order = []
        const map = ({})
        for (let i = 0; i < filteredPages.length; i++) {
            const p = filteredPages[i]
            const g = p.group || "Other"
            if (!map[g]) { map[g] = []; order.push(g) }
            map[g].push({ page: p, index: pages.indexOf(p) })
        }
        return order.map(g => ({ title: g, items: map[g] }))
    }
    readonly property var zoneNames: ["left", "center", "right"]
    readonly property var modNames: ["SUPER", "CTRL", "ALT", "SHIFT"]
    // Maps Theme shape names → Hyprland decoration.rounding (base 12 × shapeScale).
    // sharp/soft/default/round/pill stay in lockstep with Theme.shapeScales.
    readonly property var shapeToRounding: ({ none: 0, sharp: 0, square: 0,
                                              soft: 6, slight: 6, small: 6, xs: 6,
                                              medium: 12, rounded: 12, "default": 12,
                                              large: 18, soft: 18, round: 18, lg: 18,
                                              xl: 24, extra: 24, pill: 30 })

    // keybind editor state: which bind is open, and the modifiers/key being typed
    property int editingLine: -1
    property var edMods: ({})
    property string edKey: ""

    function has(x) { return x !== null && x !== undefined }
    function isPct(key) { return key.indexOf("opacity") >= 0 || key.indexOf("strength") >= 0 }
    function beginEdit(b) {
        if (editingLine === b.line) { editingLine = -1; return }
        const m = ({})
        for (let i = 0; i < b.mods.length; i++) m[b.mods[i]] = true
        edMods = m
        edKey = b.key
        editingLine = b.line
    }
    function toggleMod(name) {
        const m = Object.assign({}, edMods)
        m[name] = !m[name]
        edMods = m
    }
    function saveEdit(b) {
        const parts = modNames.filter(n => edMods[n] === true)
        parts.push(edKey.trim())
        RiceSettings.keybindSet(b.line, b.combo, parts.join(" + "))
        editingLine = -1
    }
    function roundingFor(name) {
        const n = String(name).toLowerCase()
        if (/^\d+$/.test(n)) return Math.max(0, Math.min(40, parseInt(n, 10)))
        const r = shapeToRounding[n]
        return r === undefined ? 12 : r
    }
    function pageIs(id) { return pages[page] && pages[page].id === id }
    function jumpToFirstMatch() {
        if (filteredPages.length > 0) page = pages.indexOf(filteredPages[0])
        stage.forceActiveFocus()
    }

    onPageChanged: {
        editingLine = -1
        RiceSettings.keybindsWanted = opened && pageIs("keybinds")
        if (RiceSettings.keybindsWanted) RiceSettings.refreshKeybinds()
        if (opened && pageIs("controls")) RiceSettings.refreshControls()
        if (opened && pageIs("display")) RiceSettings.refreshDisplays()
    }

    // nearest of the three speeds, so an older custom value still highlights a chip
    readonly property real motionStep: BarSettings.speed < 0.9 ? 0.8 : BarSettings.speed > 1.25 ? 1.5 : 1
    property real reveal: opened ? 1 : 0
    // Quick in, quicker out. Fully interruptible: toggling mid-animation just reverses it.
    Behavior on reveal {
        NumberAnimation {
            duration: root.opened ? Motion.sheetInMs : Motion.sheetOutMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.opened || BarSettings.slide ? Motion.decel : Motion.accel
        }
    }

    function open() {
        closeTimer.stop()
        RiceSettings.refresh()
        windowVisible = true
        opened = true
        RiceSettings.keybindsWanted = pageIs("keybinds")
        if (RiceSettings.keybindsWanted) RiceSettings.refreshKeybinds()
    }
    function close() {
        opened = false
        editingLine = -1
        RiceSettings.keybindsWanted = false
        closeTimer.restart()
    }
    function toggle() { if (opened) close(); else open() }
    function goto(name) {
        for (let i = 0; i < pages.length; i++)
            if (pages[i].id === name) { page = i; return }
    }

    Timer { id: closeTimer; interval: Motion.sheetOutMs + 30; onTriggered: root.windowVisible = false }
    // pick up changes made from the terminal or another process while the menu is open;
    // the Controls page only needs the (much cheaper) live values
    Timer {
        interval: 3000
        running: root.opened
        repeat: true
        onTriggered: {
            if (root.pageIs("controls")) RiceSettings.refreshControls()
            else if (root.pageIs("display")) RiceSettings.refreshDisplays()
            else RiceSettings.refresh()
        }
    }

    IpcHandler {
        target: "settings"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
        function page(name: string): void { root.goto(name); root.open() }
    }

    // "custom/media-time" -> "media-time"
    function pretty(id) { return id.indexOf("/") >= 0 ? id.substring(id.indexOf("/") + 1) : id }
    function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1) }

    PanelWindow {
        id: win
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; left: true; right: true }
        visible: root.windowVisible
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:settings"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.opened

            Keys.onEscapePressed: {
                if (searchInput.text !== "") { searchInput.text = ""; stage.forceActiveFocus() }
                else root.close()
            }
            Keys.onPressed: event => {
                if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + Math.min(9, root.pages.length)) {
                    root.page = event.key - Qt.Key_1
                    event.accepted = true
                } else if (stage.activeFocus && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                    const n = root.pages.length
                    root.page = (root.page + (event.key === Qt.Key_Down ? 1 : n - 1)) % n
                    event.accepted = true
                } else if (event.key === Qt.Key_Slash
                           || (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier))) {
                    if (!card.compact) searchInput.forceActiveFocus()
                    event.accepted = true
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "#000000"
                opacity: Look.scrim * root.reveal
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            SlideSurface { target: card; edge: BarSettings.slideEdge }

            Rectangle {
                id: card
                width: Math.min(1120, stage.width - 64)
                height: Math.min(720, stage.height - 64)
                x: (parent.width - width) / 2
                y: (1 - Motion.dock) * (parent.height - height) / 2
                    + Motion.dock * (BarSettings.slideEdge === "bottom" ? parent.height - height + (1 - root.reveal) * (height + 40) : (root.reveal - 1) * (height + 40))
                radius: Theme.r(28)
                color: Theme.alpha(M3.surface, BarSettings.panelAlpha * (1 - Motion.dock))
                border.width: BarSettings.slide ? 0 : Preferences.bw(1)
                border.color: Surface.border
                opacity: BarSettings.slide ? 1 : Math.min(1, root.reveal * 1.25)
                scale: BarSettings.slide || spawn.active ? 1 : 0.95 + 0.05 * root.reveal
                transform: [
                    Scale { origin.x: card.width / 2; origin.y: card.height / 2; xScale: BarSettings.slide ? 1 : spawn.sx; yScale: BarSettings.slide ? 1 : spawn.sy },
                    Translate { x: BarSettings.slide ? 0 : spawn.dx; y: BarSettings.slide ? 0 : spawn.dy }
                ]
                BarSpawn { id: spawn; card: card; reveal: root.reveal }
                layer.enabled: BarSettings.shadows && !BarSettings.slide
                layer.effect: MultiEffect {
                    shadowEnabled: BarSettings.shadows
                    shadowColor: "#000000"
                    shadowOpacity: Surface.shadowOpacity
                    shadowBlur: BarSettings.shadowSize
                    shadowVerticalOffset: BarSettings.shadowLength
                    shadowHorizontalOffset: 0
                    autoPaddingEnabled: true
                }
                clip: true

                MouseArea { anchors.fill: parent }

                // narrow screens: the sidebar folds down to icons
                readonly property bool compact: width < 860

                // ---- sidebar (inset rounded rail) --------------------------------
                Rectangle {
                    id: rail
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 12
                    width: card.compact ? 68 : 268
                    radius: Theme.r(22)
                    color: M3.surfaceContainer
                    border.width: Preferences.bw(1)
                    border.color: M3.outlineVariant
                    clip: true
                    Behavior on width {
                        NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                    }

                    Text {
                        id: railTitle
                        visible: !card.compact
                        x: 20; y: 18
                        text: "Settings"
                        font.family: M3.font
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        color: M3.surfaceText
                    }

                    // Search field
                    Rectangle {
                        id: searchBox
                        visible: !card.compact
                        x: 16
                        y: railTitle.y + railTitle.height + 16
                        width: parent.width - 32
                        height: 38
                        radius: Theme.r(12)
                        color: M3.surfaceContainerHigh
                        border.width: Preferences.bw(searchInput.activeFocus ? 1.5 : 0)
                        border.color: M3.primary
                        Behavior on border.width { NumberAnimation { duration: Motion.panel(120) } }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰍉"
                            font.family: M3.font
                            font.pixelSize: 14
                            color: searchInput.activeFocus ? M3.primary : M3.surfaceVariantText
                        }
                        TextInput {
                            id: searchInput
                            anchors.fill: parent
                            anchors.leftMargin: 34
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: M3.font
                            font.pixelSize: 13
                            color: M3.surfaceText
                            clip: true
                            selectByMouse: true
                            onTextChanged: root.searchText = text
                            // Enter jumps to the first match and hands the keyboard back
                            Keys.onReturnPressed: root.jumpToFirstMatch()
                            Keys.onEnterPressed: root.jumpToFirstMatch()
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 34
                            anchors.verticalCenter: parent.verticalCenter
                            visible: searchInput.text === ""
                            text: "Search settings\u2026  ( / )"
                            font.family: M3.font
                            font.pixelSize: 13
                            color: M3.surfaceVariantText
                        }
                    }

                    Flickable {
                        id: railFlick
                        y: card.compact ? 16 : searchBox.y + searchBox.height + 14
                        width: parent.width
                        height: parent.height - y - (card.compact ? 12 : railHint.height + 28)
                        contentHeight: railCol.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: railCol
                            x: 12
                            width: parent.width - 24
                            spacing: 14

                            Repeater {
                                model: root.pageGroups
                                delegate: Column {
                                    required property var modelData
                                    width: parent.width
                                    spacing: 4

                                    Text {
                                        visible: !card.compact
                                        leftPadding: 10
                                        height: visible ? 22 : 0
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData.title.toUpperCase()
                                        font.family: M3.font
                                        font.pixelSize: 11
                                        font.letterSpacing: 1.1
                                        font.weight: Font.Medium
                                        color: M3.surfaceVariantText
                                    }

                                    Repeater {
                                        model: modelData.items
                                        delegate: Rectangle {
                                            id: tab
                                            required property var modelData
                                            readonly property bool current: root.page === modelData.index
                                            width: parent.width
                                            height: 42
                                            radius: Theme.r(12)
                                            color: current ? M3.primaryContainer
                                                 : (tabMa.containsMouse ? M3.surfaceContainerHigh : "transparent")
                                            scale: tabMa.pressed ? 0.97 : 1.0
                                            Behavior on color { ColorAnimation { duration: Motion.panel(140) } }
                                            Behavior on scale {
                                                NumberAnimation {
                                                    duration: Motion.panel(130)
                                                    easing.type: Easing.BezierSpline
                                                    easing.bezierCurve: Motion.spring
                                                }
                                            }

                                            // accent notch on the current page
                                            Rectangle {
                                                x: 3
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 3
                                                height: tab.current ? 18 : 0
                                                radius: 2
                                                color: M3.primary
                                                opacity: tab.current ? 1 : 0
                                                Behavior on height {
                                                    NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                                                }
                                                Behavior on opacity { NumberAnimation { duration: Motion.panel(140) } }
                                            }

                                            Row {
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: card.compact ? (parent.width - width) / 2 : 14
                                                spacing: 12
                                                Text {
                                                    text: tab.modelData.page.glyph
                                                    font.family: M3.font
                                                    font.pixelSize: 17
                                                    color: tab.current ? M3.primaryContainerText : M3.surfaceVariantText
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(140) } }
                                                }
                                                Text {
                                                    visible: !card.compact
                                                    text: tab.modelData.page.label
                                                    font.family: M3.font
                                                    font.pixelSize: 14
                                                    font.weight: tab.current ? Font.DemiBold : Font.Normal
                                                    color: tab.current ? M3.primaryContainerText : M3.surfaceText
                                                }
                                            }
                                            MouseArea {
                                                id: tabMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.page = tab.modelData.index
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: root.pageGroups.length === 0
                                leftPadding: 10
                                text: "No page matches."
                                font.family: M3.font
                                font.pixelSize: 12
                                color: M3.surfaceVariantText
                            }
                        }
                    }

                    Text {
                        id: railHint
                        visible: !card.compact
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 16
                        wrapMode: Text.WordWrap
                        text: "Esc closes  \u00b7  1\u2013" + Math.min(9, root.pages.length) + " or \u2191\u2193 switch  \u00b7  / searches"
                        font.family: M3.font
                        font.pixelSize: 11
                        color: M3.surfaceVariantText
                    }
                }

                // ---- content -----------------------------------------------------
                Item {
                    id: content
                    anchors.left: rail.right
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 22
                    anchors.leftMargin: 26

                    // live status: Applying... while ricectl works, Saved when it lands
                    Rectangle {
                        id: pill
                        z: 4
                        anchors.top: parent.top
                        anchors.right: parent.right
                        height: 28
                        width: pillRow.implicitWidth + 26
                        radius: Theme.r(12)
                        color: RiceSettings.busy ? M3.primaryContainer : M3.a(M3.primary, 0.16)
                        opacity: (RiceSettings.busy || RiceSettings.saved) ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Motion.panel(180) } }
                        Behavior on color { ColorAnimation { duration: Motion.panel(160) } }

                        property real pulse: 1
                        SequentialAnimation on pulse {
                            running: RiceSettings.busy && root.opened
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.3; duration: Motion.panel(380) }
                            NumberAnimation { to: 1.0; duration: Motion.panel(380) }
                        }
                        Row {
                            id: pillRow
                            anchors.centerIn: parent
                            spacing: 8
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                anchors.verticalCenter: parent.verticalCenter
                                color: M3.primary
                                opacity: RiceSettings.busy ? pill.pulse : 1
                            }
                            Text {
                                text: RiceSettings.busy ? "Applying\u2026" : "Saved"
                                font.family: M3.font
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: M3.primaryContainerText
                            }
                        }
                    }

                    // 1. Shell ------------------------------------------------------
                    SettingsPage {
                        index: 5; current: root.page
                        title: root.pages[5].label; subtitle: root.pages[5].sub
                        SettingsGroup {
                            title: "Mode"
                            footer: "Super+G opens the Do Not Disturb / Focus wheel (pick the active one again to leave it). Super+Shift+G stays gamer mode. Modes are temporary: Default restores everything. Focus stops the programs listed in focus-stop.txt (Rofi by default)."
                            SettingsRow {
                                title: "Interface mode"
                                desc: "Default: everyday desktop. Do Not Disturb: solid, calm, no blur or notifications. Focus: no bar, only the Focus hub (timer, notes, files, stats) and app search"
                                Row {
                                    spacing: 6
                                    SettingsChip { label: "Default"; selected: Preferences.uiMode === "default"; onClicked: Preferences.setMode("active") }
                                    SettingsChip { label: "Do Not Disturb"; selected: Preferences.dnd; onClicked: Preferences.setMode("dnd") }
                                    SettingsChip { label: "Focus"; selected: Preferences.focusMode; onClicked: Preferences.setMode("focus") }
                                }
                            }
                        }
                        SettingsGroup {
                            title: "Panels and widgets"
                            footer: "Turning one off unloads it completely (no memory, no timers). Its keybind simply does nothing."
                            Repeater {
                                model: RiceSettings.compIds
                                delegate: SettingsRow {
                                    id: compRow
                                    required property string modelData
                                    readonly property var c: RiceSettings.comp(modelData)
                                    title: c ? c.label : ""
                                    desc: c ? c.desc : ""
                                    SettingsSwitch {
                                        checked: compRow.c ? compRow.c.enabled : false
                                        enabled: compRow.c ? !compRow.c.protected : false
                                        onToggled: v => RiceSettings.setComponent(compRow.modelData, v)
                                    }
                                }
                            }
                        }
                    }

                    // 2. Bar --------------------------------------------------------
                    SettingsPage {
                        index: 3; current: root.page
                        title: root.pages[3].label; subtitle: root.pages[3].sub

                        SettingsGroup {
                            title: "Bar"
                            SettingsRow {
                                title: "Show bar"
                                desc: "Turn the Quickshell bar on or off"
                                SettingsSwitch { checked: BarSettings.enabled; onToggled: v => BarSettings.set("enabled", v) }
                            }
                            SettingsRow {
                                title: "Position"
                                desc: "Screen edge"
                                Row {
                                    spacing: 6
                                SettingsChip { label: "Top"; selected: BarSettings.position === "top"; onClicked: BarSettings.set("position", "top") }
                                SettingsChip { label: "Bottom"; selected: BarSettings.position === "bottom"; onClicked: BarSettings.set("position", "bottom") }
                                SettingsChip { label: "Left"; selected: BarSettings.position === "left"; onClicked: BarSettings.set("position", "left") }
                                SettingsChip { label: "Right"; selected: BarSettings.position === "right"; onClicked: BarSettings.set("position", "right") }
                                }
                            }
                            SettingsRow {
                                title: "Style"
                                desc: "Super+Q opens the clock, Super+W the wallpapers, both grow out of the bar"
                                Row {
                                    spacing: 6
                                SettingsChip { label: "Spacious"; selected: BarSettings.style === "full"; onClicked: BarSettings.set("style", "full") }
                                SettingsChip { label: "Compact"; selected: BarSettings.style === "island"; onClicked: BarSettings.set("style", "island") }
                                }
                            }
                            SettingsRow {
                                title: "Workspace style"
                                desc: "How workspace indicators look. Kanji uses Japanese numerals (一 二 三 …); Ghost keeps the playful glyph style."
                                Flow {
                                    width: 420
                                    spacing: 6
                                    SettingsChip { label: "Liquid"; selected: BarSettings.workspaceStyle === "liquid"; onClicked: BarSettings.set("workspaceStyle", "liquid") }
                                    SettingsChip { label: "Pills"; selected: (BarSettings.workspaceStyle || "pills") === "pills"; onClicked: BarSettings.set("workspaceStyle", "pills") }
                                    SettingsChip { label: "Numbers"; selected: BarSettings.workspaceStyle === "numbers"; onClicked: BarSettings.set("workspaceStyle", "numbers") }
                                    SettingsChip { label: "Kanji"; selected: BarSettings.workspaceStyle === "kanji"; onClicked: BarSettings.set("workspaceStyle", "kanji") }
                                    SettingsChip { label: "Dots"; selected: BarSettings.workspaceStyle === "dots"; onClicked: BarSettings.set("workspaceStyle", "dots") }
                                    SettingsChip { label: "Squares"; selected: BarSettings.workspaceStyle === "squares"; onClicked: BarSettings.set("workspaceStyle", "squares") }
                                    SettingsChip { label: "Rings"; selected: ["rings", "circles", "sonic"].indexOf(BarSettings.workspaceStyle) >= 0; onClicked: BarSettings.set("workspaceStyle", "rings") }
                                    SettingsChip { label: "Bubbles"; selected: BarSettings.workspaceStyle === "bubbles"; onClicked: BarSettings.set("workspaceStyle", "bubbles") }
                                    SettingsChip { label: "Ghost"; selected: BarSettings.workspaceStyle === "ghost"; onClicked: BarSettings.set("workspaceStyle", "ghost") }
                                }
                            }
                            SettingsRow {
                                title: "OBS indicator"
                                desc: "Show OBS Studio activity (recording / streaming / virtual camera) when OBS is running. Requires obs-websocket; optional password in secrets.json as obsPassword."
                                SettingsSwitch { checked: BarSettings.obsEnabled; onToggled: v => BarSettings.set("obsEnabled", v) }
                            }
                            SettingsRow {
                                title: "Bar blur"
                                desc: "Same switch as Transparency & Effects → Blur (frosted bar pills)"
                                SettingsSwitch { checked: BarSettings.blur; onToggled: v => BarSettings.set("blur", v) }
                            }
                            SettingsRow {
                                title: "Clock format"
                                desc: "Choose 12-hour with AM/PM or 24-hour time"
                                Row {
                                    spacing: 6
                                    SettingsChip { label: "12-hour"; selected: !BarSettings.clock24h; onClicked: BarSettings.set("clock24h", false) }
                                    SettingsChip { label: "24-hour"; selected: BarSettings.clock24h; onClicked: BarSettings.set("clock24h", true) }
                                }
                            }
                            SettingsRow {
                                id: wbRow
                                title: "Waybar"
                                desc: has ? "Still on this system. Remove its config, or uninstall it completely." : "Gone. Nothing left to remove."
                                property bool has: false
                                property string armed: ""
                                Timer { id: wbDisarm; interval: 4000; onTriggered: wbRow.armed = "" }
                                Process {
                                    id: wbCheck
                                    command: ["sh", "-c", "command -v waybar >/dev/null || [ -d \"$HOME/.config/waybar\" ]"]
                                    running: true
                                    onExited: code => wbRow.has = (code === 0)
                                }
                                Row {
                                    spacing: 6
                                    SettingsChip {
                                        visible: wbRow.has
                                        label: wbRow.armed === "cfg" ? "Click again to confirm" : "Remove config"
                                        selected: wbRow.armed === "cfg"
                                        onClicked: {
                                            if (wbRow.armed !== "cfg") { wbRow.armed = "cfg"; wbDisarm.restart(); return }
                                            wbRow.armed = ""
                                            Quickshell.execDetached(["bash", Quickshell.shellDir + "/scripts/remove-waybar.sh"])
                                            wbRecheck.restart()
                                        }
                                    }
                                    SettingsChip {
                                        visible: wbRow.has
                                        danger: true
                                        label: wbRow.armed === "pkg" ? "Click again to confirm" : "Uninstall"
                                        selected: wbRow.armed === "pkg"
                                        onClicked: {
                                            if (wbRow.armed !== "pkg") { wbRow.armed = "pkg"; wbDisarm.restart(); return }
                                            wbRow.armed = ""
                                            Quickshell.execDetached(["sh", "-c", "bash \"" + Quickshell.shellDir + "/scripts/remove-waybar.sh\"; pacman -Qq waybar >/dev/null 2>&1 && pkexec pacman -Rns --noconfirm waybar"])
                                            wbRecheck.restart()
                                        }
                                    }
                                }
                                Timer { id: wbRecheck; interval: 6000; onTriggered: wbCheck.running = true }
                            }
                        }

                    }

                    // Weather -----------------------------------------------------
                    SettingsPage {
                        index: 4; current: root.page
                        title: root.pages[4].label; subtitle: root.pages[4].sub

                        SettingsGroup {
                            title: "Weather"
                            footer: "Shown in the bar and in the clock drawer's Weather tab. API keys are saved in secrets.json, which is kept out of git."
                            SettingsRow {
                                title: "Show weather"
                                desc: "Weather in the bar and the Weather tab of the clock drawer"
                                SettingsSwitch { checked: Preferences.weatherEnabled; onToggled: v => Preferences.set("weatherEnabled", v) }
                            }
                            SettingsRow {
                                title: "Temperature unit"
                                desc: "Celsius or Fahrenheit"
                                Row {
                                    spacing: 6
                                    SettingsChip { label: "\u00b0C"; selected: Preferences.weatherUnit === "c"; onClicked: Preferences.set("weatherUnit", "c") }
                                    SettingsChip { label: "\u00b0F"; selected: Preferences.weatherUnit === "f"; onClicked: Preferences.set("weatherUnit", "f") }
                                }
                            }
                            SettingsRow {
                                title: "Weather service"
                                desc: "Open-Meteo needs no key. The others need a free API key from their website"
                                Row {
                                    spacing: 6
                                    Repeater {
                                        model: Weather.providerOrder
                                        delegate: SettingsChip {
                                            required property string modelData
                                            label: Weather.providers[modelData].name
                                            selected: Weather.providerId === modelData
                                            onClicked: Preferences.set("weatherProvider", modelData)
                                        }
                                    }
                                }
                            }
                            SettingsRow {
                                visible: Weather.needsKey
                                title: Weather.provider.name + " API key"
                                desc: Weather.error !== "" ? Weather.error
                                    : (Weather.apiKey === "" ? "Get a free key at " + Weather.provider.keyUrl + ", paste it here and press Enter"
                                                              : "Saved. Clear the field to remove it")
                                SettingsField {
                                    secret: true
                                    text: Weather.apiKey
                                    placeholder: "Paste API key"
                                    onSubmitted: v => Preferences.setSecret("weatherKey_" + Weather.providerId, v)
                                }
                            }
                            SettingsRow {
                                title: "Location"
                                desc: Weather.manual ? "Latitude, longitude. Clear the field to use your IP address again"
                                                     : "Guessed from your IP address (" + (Weather.geoPlace !== "" ? Weather.geoPlace : "locating\u2026") + "). Enter latitude, longitude to pin it, e.g. 9.59, 76.52"
                                SettingsField {
                                    text: Weather.manual ? Preferences.weatherLat + ", " + Preferences.weatherLon : ""
                                    placeholder: "Auto (from IP)"
                                    onSubmitted: v => {
                                        if (v === "") { Preferences.set("weatherLat", 0); Preferences.set("weatherLon", 0); return }
                                        const m = v.match(/^\s*(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)\s*$/)
                                        if (!m || Math.abs(Number(m[1])) > 90 || Math.abs(Number(m[2])) > 180) {
                                            Preferences.reportError("Use latitude, longitude, e.g. 9.59, 76.52")
                                            return
                                        }
                                        Preferences.set("weatherLat", Number(m[1]))
                                        Preferences.set("weatherLon", Number(m[2]))
                                    }
                                }
                            }
                        }
                    }

                    // 8. Matugen ----------------------------------------------------
                    SettingsPage {
                        index: 1; current: root.page
                        title: root.pages[1].label; subtitle: root.pages[1].sub

                        SettingsGroup {
                            id: mgGroup
                            title: "Colour style"
                            property string chosen: ""
                            FileView {
                                path: Quickshell.env("HOME") + "/.local/state/hypr-wallpaper/scheme"
                                watchChanges: true
                                onFileChanged: reload()
                                onLoaded: mgGroup.chosen = text().trim()
                            }
                            Repeater {
                                model: [
                                    { l: "Vibrant", s: "scheme-vibrant",     d: "Bold and saturated" },
                                    { l: "Spicy",   s: "scheme-expressive", d: "One odd colour out, different from the wallpaper's" },
                                    { l: "Fruity",  s: "scheme-fruit-salad", d: "Playful, warm hues" },
                                    { l: "Calm",    s: "scheme-tonal-spot", d: "Soft and low on colour" },
                                    { l: "True",    s: "scheme-fidelity",   d: "Stays as close to the wallpaper as possible" },
                                    { l: "Content", s: "scheme-content",    d: "Built from the colours in the image" },
                                    { l: "Rainbow", s: "scheme-rainbow",    d: "Spread across the spectrum" },
                                    { l: "Neutral", s: "scheme-neutral",    d: "Barely any colour" },
                                    { l: "Mono",    s: "scheme-monochrome", d: "Greyscale" }
                                ]
                                SettingsRow {
                                    id: mgRow
                                    required property var modelData
                                    readonly property bool active: mgGroup.chosen === modelData.s || (mgGroup.chosen === "" && modelData.s === "scheme-vibrant")
                                    title: modelData.l
                                    desc: modelData.d
                                    SettingsChip {
                                        label: mgRow.active ? "Active" : "Use"
                                        selected: mgRow.active
                                        onClicked: {
                                            mgGroup.chosen = mgRow.modelData.s
                                            Quickshell.execDetached(["sh", "-c", "d=$HOME/.local/state/hypr-wallpaper; mkdir -p $d; echo " + mgRow.modelData.s + " > $d/scheme; exec bash $HOME/.config/hypr/Scripts/wallpaper-next.sh \"$(cat $d/current)\""])
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 3. Appearance -------------------------------------------------
                    SettingsPage {
                        index: 0; current: root.page
                        title: root.pages[0].label; subtitle: root.pages[0].sub

                        SettingsGroup {
                            title: "Colours"
                            SettingsRow {
                                title: "Colour source"
                                desc: "Wallpaper follows matugen; Custom uses your saved palette"
                                SettingsChip {
                                    label: "Wallpaper"
                                    selected: Theme.mode === "wallpaper"
                                    onClicked: RiceSettings.themectl(["mode", "wallpaper"])
                                }
                                SettingsChip {
                                    label: "Custom"
                                    selected: Theme.mode === "custom"
                                    onClicked: RiceSettings.themectl(["mode", "custom"])
                                }
                            }
                            SettingsRow {
                                title: "Wallpaper"
                                divider: false
                                SettingsChip { label: "Previous"; onClicked: RiceSettings.wallpaper("--prev") }
                                SettingsChip { label: "Random"; onClicked: RiceSettings.wallpaper("--random") }
                                SettingsChip { label: "Next"; onClicked: RiceSettings.wallpaper("") }
                            }
                        }

                        SettingsGroup {
                            title: "Wallpaper transition"
                            footer: "Used by wallpaper-next.sh (xwww/awww). This controls the transition look when changing wallpapers, without changing the wallpaper picker UI."
                            SettingsRow {
                                title: "Mode"
                                desc: "Cycle uses transitions in order; Random picks one each change."
                                Row {
                                    spacing: 8
                                    SettingsChip { label: "Cycle"; selected: (RiceSettings.transitionMode || "cycle") === "cycle"; onClicked: RiceSettings.setTransition("mode", "cycle") }
                                    SettingsChip { label: "Random"; selected: RiceSettings.transitionMode === "random"; onClicked: RiceSettings.setTransition("mode", "random") }
                                }
                            }
                            SettingsRow {
                                title: "Transition type"
                                desc: "Optional fixed type (xwww names like fade, wipe, grow, outer, wave, center, any). Leave empty to use the list/cycle."
                                SettingsField {
                                    width: 140
                                    text: RiceSettings.transitionType || ""
                                    placeholder: "e.g. grow"
                                    onSubmitted: v => RiceSettings.setTransition("type", v)
                                }
                            }
                            SettingsRow {
                                title: "Duration (s)"
                                SettingsField { width: 90; text: String(RiceSettings.transitionDuration || 1.5); placeholder: "1.5"; onSubmitted: v => RiceSettings.setTransition("duration", v) }
                            }
                            SettingsRow {
                                title: "FPS"
                                divider: false
                                SettingsField { width: 90; text: String(RiceSettings.transitionFps || 60); placeholder: "60"; onSubmitted: v => RiceSettings.setTransition("fps", v) }
                            }
                        }

                        SettingsGroup {
                            title: "Corner shape"
                            footer: "One control for every corner: shell, Rofi and Hyprland windows. Pick sharp for square edges, soft/default/round for more curve. Border size is set below."
                            SettingsRow {
                                title: "Shape"
                                divider: false
                                Repeater {
                                    // Filter out "pill" so it never appears as a shape option
                                    model: Theme.shapeOrder.filter(s => String(s).toLowerCase() !== "pill")
                                    delegate: SettingsChip {
                                        required property string modelData
                                        label: modelData
                                        selected: Theme.shapeName === modelData
                                        onClicked: {
                                            Theme.setShape(modelData)
                                            RiceSettings.hyprSet("decoration.rounding", root.roundingFor(modelData))
                                        }
                                    }
                                }
                            }
                        }
                        SettingsGroup {
                            title: "Slide and motion"
                            SettingsRow {
                                title: "Slide"
                                desc: "Bar and panels attach to a screen edge and slide out of it. Off makes them float."
                                SettingsSwitch { checked: BarSettings.slide; onToggled: v => BarSettings.set("slide", v) }
                            }
                            SettingsRow {
                                title: "Animation"
                                desc: "How everything moves: bar, panels, menus and widgets"
                                Flow {
                                    width: 420
                                    spacing: 6
                                    SettingsChip { label: "Calm"; selected: !Preferences.reducedMotion && root.motionStep === 0.8
                                        onClicked: { Preferences.set("reducedMotion", false); BarSettings.set("speed", 0.8) } }
                                    SettingsChip { label: "Smooth"; selected: !Preferences.reducedMotion && root.motionStep === 1
                                        onClicked: { Preferences.set("reducedMotion", false); BarSettings.set("speed", 1) } }
                                    SettingsChip { label: "Quick"; selected: !Preferences.reducedMotion && root.motionStep === 1.5
                                        onClicked: { Preferences.set("reducedMotion", false); BarSettings.set("speed", 1.5) } }
                                    SettingsChip { label: "Reduced"; selected: Preferences.reducedMotion
                                        onClicked: Preferences.set("reducedMotion", true) }
                                }
                            }
                        }
                            SettingsGroup {
                                title: "Widget sizes"
                                SettingsRow {
                                    title: "Workspaces"
                                    desc: "Workspace indicators only — numbers, kanji and dots in both bar styles"
                                    SettingsSlider {
                                        value: BarSettings.wsScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("wsScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Distro logo"
                                    desc: "The Nix snowflake launcher logo only"
                                    SettingsSlider {
                                        value: BarSettings.archScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("archScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Clock"
                                    desc: "Clock text only — does not resize weather or workspaces"
                                    SettingsSlider {
                                        value: BarSettings.clockScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("clockScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Weather"
                                    desc: "Weather icon and temperature only"
                                    SettingsSlider {
                                        value: BarSettings.weatherScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("weatherScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "OBS indicator"
                                    desc: "OBS status text only (when the OBS indicator is on)"
                                    SettingsSlider {
                                        value: BarSettings.obsScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("obsScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Bar icons & media"
                                    desc: "Tray / quick-action icons and the now-playing text only"
                                    SettingsSlider {
                                        value: BarSettings.iconScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("iconScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Layout & menu buttons"
                                    desc: "Layout indicator, its switch popup, and the ☰ / ⏻ buttons only"
                                    SettingsSlider {
                                        value: BarSettings.menuScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("menuScale", v)
                                    }
                                }
                                SettingsRow {
                                    title: "Battery"
                                    desc: "Battery icon and percentage only (shown while charging or low)"
                                    SettingsSlider {
                                        value: BarSettings.batScale
                                        from: 0.7; to: 1.5; step: 0.05; decimals: 0
                                        displayScale: 100; suffix: "%"
                                        onMoved: v => BarSettings.set("batScale", v)
                                    }
                                }
                            }
                    }

                    // 9. Transparency & Effects ---------------------------------------------
                    SettingsPage {
                        index: 2; current: root.page
                        title: root.pages[2].label; subtitle: root.pages[2].sub

                        SettingsGroup {
                            title: "Transparency"
                            footer: "Applies to Quickshell menus only. Window opacity and window blur live under Hyprland. Stage Manager is never blurred."
                            SettingsRow {
                                title: "Borders"
                                desc: "Outlines around Quickshell panels, cards, inputs and widgets, plus Hyprland window borders. Off = no borders anywhere (Stage Manager and the screenshot selection box excepted)"
                                SettingsSwitch { checked: Preferences.borders; onToggled: v => Preferences.set("borders", v) }
                            }
                            SettingsRow {
                                title: "Transparency"
                                desc: "Off = solid panels. On = see-through, with the compositor blur behind"
                                SettingsSwitch {
                                    checked: BarSettings.transparent
                                    onToggled: v => BarSettings.set("transparent", v)
                                }
                            }
                            SettingsRow {
                                title: "Panel opacity"
                                desc: "Background of Quickshell menus only (30% is the readability floor, 100% solid). Windows are separate. Applies live and is saved."
                                SettingsChip { label: "Reset"; onClicked: Preferences.reset("panelOpacity") }
                                SettingsSlider {
                                    value: Preferences.panelOpacity
                                    from: 30; to: 100; step: 1; decimals: 0
                                    suffix: "%"
                                    onMoved: v => Preferences.setPanelOpacity(v)
                                    onCommitted: v => Preferences.setPanelOpacity(v)
                                }
                            }
                            SettingsRow {
                                title: "Blur"
                                desc: "Compositor blur behind Quickshell menus (not Stage Manager, not windows)"
                                divider: false
                                SettingsSwitch {
                                    checked: BarSettings.blur
                                    onToggled: v => BarSettings.set("blur", v)
                                }
                            }
                        
                        }

                        SettingsGroup {
                            title: "Shadows"
                            footer: "One soft shadow recipe shared by every raised Quickshell surface."
                            SettingsRow {
                                title: "Shadows"
                                desc: "Master switch for drop shadows"
                                SettingsSwitch {
                                    checked: BarSettings.shadows
                                    onToggled: v => BarSettings.set("shadows", v)
                                }
                            }
                            SettingsRow {
                                title: "Shadow size"
                                desc: "Soft falloff and spread; used consistently by raised panels"
                                SettingsSlider {
                                    value: BarSettings.shadowSize
                                    from: 0; to: 1; step: 0.05; decimals: 0
                                    displayScale: 100; suffix: "%"
                                    onMoved: v => BarSettings.set("shadowSize", v)
                                    onCommitted: v => BarSettings.set("shadowSize", v)
                                }
                            }
                            SettingsRow {
                                title: "Shadow length"
                                desc: "Vertical lift of the shadow"
                                divider: false
                                SettingsSlider {
                                    value: BarSettings.shadowLength
                                    from: 0; to: 24; step: 1; decimals: 0
                                    suffix: " px"
                                    onMoved: v => BarSettings.set("shadowLength", v)
                                    onCommitted: v => BarSettings.set("shadowLength", v)
                                }
                            }
                        }
                    }

                    // 4. Hyprland ---------------------------------------------------
                    SettingsPage {
                        index: 6; current: root.page
                        title: root.pages[6].label; subtitle: root.pages[6].sub

                        LayoutPreview {
                            gapsIn: RiceSettings.hyprVal("general.gaps_in", 5)
                            gapsOut: RiceSettings.hyprVal("general.gaps_out", 10)
                            rounding: RiceSettings.hyprVal("decoration.rounding", 12)
                            borderSize: RiceSettings.hyprVal("general.border_size", 2)
                        }

                        Repeater {
                            model: ["Layout", "Windows", "Effects"]
                            delegate: SettingsGroup {
                                id: hyprGroup
                                required property string modelData
                                readonly property var keys: RiceSettings.hyprKeys[modelData] || []
                                visible: keys.length > 0
                                title: modelData
                                footer: modelData === "Layout" ? "Border size 0 removes window borders entirely." : ""
                                Repeater {
                                    model: hyprGroup.keys
                                    delegate: SettingsRow {
                                        id: hRow
                                        required property string modelData
                                        readonly property var h: RiceSettings.hyprItem(modelData)
                                        readonly property bool isBool: !!h && h.type === "bool"
                                        readonly property bool pct: root.isPct(modelData)
                                        title: h ? h.label : ""
                                        desc: h && h.overridden ? "changed from your look.lua" : ""
                                        SettingsChip {
                                            visible: !!(hRow.h && hRow.h.overridden)
                                            label: "Reset"
                                            onClicked: RiceSettings.hyprReset(hRow.modelData)
                                        }
                                        SettingsSwitch {
                                            visible: hRow.isBool
                                            checked: !!hRow.h && hRow.h.value === true
                                            onToggled: v => RiceSettings.hyprSet(hRow.modelData, v)
                                        }
                                        SettingsSlider {
                                            visible: !hRow.isBool && !!hRow.h
                                            value: (hRow.h && hRow.h.value !== null && hRow.h.value !== undefined) ? hRow.h.value : 0
                                            from: hRow.h ? hRow.h.min : 0
                                            to: hRow.h ? hRow.h.max : 1
                                            step: hRow.h ? hRow.h.step : 1
                                            decimals: 0
                                            displayScale: hRow.pct ? 100 : 1
                                            suffix: hRow.pct ? "%" : ""
                                            onMoved: v => RiceSettings.hyprSet(hRow.modelData, v)
                                            onCommitted: v => RiceSettings.hyprSet(hRow.modelData, v)
                                        }
                                    }
                                }
                            }
                        }
                        SettingsGroup {
                            footer: "Changes apply instantly and are saved to config/settings.lua, which hyprland.lua loads last."
                            SettingsRow {
                                title: "Reset everything"
                                desc: "Back to the values in look.lua"
                                divider: false
                                SettingsChip { label: "Reset all"; danger: true; onClicked: RiceSettings.hyprResetAll() }
                            }
                        }
                    }

                    // 5. Services ---------------------------------------------------
                    SettingsPage {
                        index: 9; current: root.page
                        title: root.pages[9].label; subtitle: root.pages[9].sub
                        SettingsGroup {
                            title: "Background services"
                            footer: "Switching one off stops it now and keeps it from starting at login."
                            Repeater {
                                model: RiceSettings.svcIds
                                delegate: SettingsRow {
                                    id: svcRow
                                    required property string modelData
                                    readonly property var s: RiceSettings.svc(modelData)
                                    title: s ? s.label : ""
                                    desc: s ? s.desc + (s.running ? "  \u00b7  running" : "  \u00b7  stopped") : ""
                                    SettingsSwitch {
                                        checked: svcRow.s ? svcRow.s.enabled : false
                                        onToggled: v => RiceSettings.setService(svcRow.modelData, v)
                                    }
                                }
                            }
                        }
                    }

                    // 6. Controls ---------------------------------------------------
                    SettingsPage {
                        index: 7; current: root.page
                        title: root.pages[7].label; subtitle: root.pages[7].sub
                        SettingsGroup {
                            title: "Display and sound"
                            footer: "Uses brightnessctl and wpctl (PipeWire), the same tools your media keys call."
                            SettingsRow {
                                title: "Brightness"
                                desc: root.has(RiceSettings.ctl.brightness) ? "" : "No backlight found (is brightnessctl installed?)"
                                SettingsSlider {
                                    enabled: root.has(RiceSettings.ctl.brightness)
                                    value: root.has(RiceSettings.ctl.brightness) ? RiceSettings.ctl.brightness : 0
                                    from: 1; to: 100; step: 1; suffix: "%"
                                    onMoved: v => RiceSettings.control("brightness", v)
                                    onCommitted: v => RiceSettings.control("brightness", v)
                                }
                            }
                            SettingsRow {
                                title: "Volume"
                                desc: root.has(RiceSettings.ctl.volume) ? "" : "wpctl not found"
                                SettingsSlider {
                                    enabled: root.has(RiceSettings.ctl.volume)
                                    value: root.has(RiceSettings.ctl.volume) ? RiceSettings.ctl.volume : 0
                                    from: 0; to: 100; step: 1; suffix: "%"
                                    onMoved: v => RiceSettings.control("volume", v)
                                    onCommitted: v => RiceSettings.control("volume", v)
                                }
                            }
                            SettingsRow {
                                title: "Mute speakers"
                                SettingsSwitch {
                                    enabled: root.has(RiceSettings.ctl.muted)
                                    checked: RiceSettings.ctl.muted === true
                                    onToggled: v => RiceSettings.setMute(v)
                                }
                            }
                            SettingsRow {
                                title: "Mute microphone"
                                divider: false
                                SettingsSwitch {
                                    enabled: root.has(RiceSettings.ctl.micMuted)
                                    checked: RiceSettings.ctl.micMuted === true
                                    onToggled: v => RiceSettings.setMicMute(v)
                                }
                            }
                        }
                    }

                    // 7. Display ----------------------------------------------------
                    SettingsPage {
                        index: 10; current: root.page
                        title: root.pages[10].label; subtitle: root.pages[10].sub
                        SettingsGroup {
                            title: "Monitors"
                            footer: "Resolution, refresh rate and scale. Changes apply immediately via Hyprland (monitor rule)."
                            Repeater {
                                model: RiceSettings.displays
                                delegate: SettingsRow {
                                    id: monRow
                                    required property var modelData
                                    readonly property var m: modelData || ({})
                                    title: (m.name || "Display") + (m.focused ? "  ·  focused" : "")
                                    desc: (m.w || 0) + "x" + (m.h || 0) + " @ " + (m.rr || 0) + "Hz  ·  scale " + (m.scale || 1)
                                    ColumnLayout {
                                        spacing: 6
                                        RowLayout {
                                            spacing: 8
                                            SettingsField {
                                                width: 150
                                                text: (m.w || 1920) + "x" + (m.h || 1080) + "@" + Math.round(m.rr || 60)
                                                placeholder: "1920x1080@60"
                                                onSubmitted: v => RiceSettings.applyDisplay(m.name, v, "auto", String(m.scale || 1))
                                            }
                                            SettingsField {
                                                width: 72
                                                text: String(m.scale || 1)
                                                placeholder: "1"
                                                onSubmitted: v => RiceSettings.applyDisplay(m.name, (m.w||1920)+"x"+(m.h||1080)+"@"+Math.round(m.rr||60), "auto", v)
                                            }
                                        }
                                        Text {
                                            visible: !!(m.desc)
                                            text: m.desc || ""
                                            color: M3.surfaceVariantText
                                            font.family: M3.font
                                            font.pixelSize: 11
                                        }
                                    }
                                }
                            }
                            Text {
                                visible: !RiceSettings.displays || RiceSettings.displays.length === 0
                                text: "No monitor info available (hyprctl not found or not on Hyprland)."
                                color: M3.surfaceVariantText
                                font.family: M3.font
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // 7. Keybinds ---------------------------------------------------
                    SettingsPage {
                        index: 8; current: root.page
                        title: root.pages[8].label; subtitle: root.pages[8].sub
                        scrollable: false

                        Item {
                            id: kbPage
                            width: parent.width
                            height: parent.height
                            property string filter: ""
                            readonly property var shown: RiceSettings.keybinds.filter(b =>
                                kbPage.filter === "" ||
                                (b.combo + " " + b.label + " " + b.category).toLowerCase().indexOf(kbPage.filter) >= 0)

                            Rectangle {
                                id: kbSearchBox
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 40
                                radius: Theme.r(12)
                                color: M3.surfaceContainerHigh
                                border.width: Preferences.bw(kbSearch.activeFocus ? 1.5 : 0)
                                border.color: M3.primary
                                TextInput {
                                    id: kbSearch
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    verticalAlignment: TextInput.AlignVCenter
                                    clip: true
                                    selectByMouse: true
                                    font.family: M3.font
                                    font.pixelSize: 13
                                    color: M3.surfaceText
                                    onTextChanged: kbPage.filter = text.toLowerCase().trim()
                                }
                                Text {
                                    visible: kbSearch.text === ""
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 16
                                    text: "Search " + RiceSettings.keybinds.length + " keybinds  (key, command, category)"
                                    font.family: M3.font
                                    font.pixelSize: 13
                                    color: M3.surfaceVariantText
                                }
                            }

                            ListView {
                                id: kbList
                                anchors.top: kbSearchBox.bottom
                                anchors.topMargin: 10
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: kbPage.shown
                                section.property: "category"
                                section.criteria: ViewSection.FullString
                                section.delegate: Text {
                                    required property string section
                                    width: kbList.width
                                    height: 34
                                    verticalAlignment: Text.AlignBottom
                                    bottomPadding: 4
                                    leftPadding: 6
                                    text: section.toUpperCase()
                                    font.family: M3.font
                                    font.pixelSize: 11
                                    font.letterSpacing: 1
                                    font.weight: Font.Medium
                                    color: M3.surfaceVariantText
                                }
                                delegate: Item {
                                    id: kbRow
                                    required property var modelData
                                    readonly property bool editing: root.editingLine === modelData.line
                                    width: kbList.width
                                    height: editing ? 118 : 48
                                    clip: true
                                    Behavior on height {
                                        NumberAnimation {
                                            duration: Motion.panel(220)
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Motion.decel
                                        }
                                    }

                                    Rectangle {
                                        id: comboBadge
                                        x: 4
                                        y: 10
                                        height: 28
                                        width: Math.min(230, comboText.implicitWidth + 22)
                                        radius: Theme.r(12)
                                        color: kbRow.editing ? M3.primaryContainer : M3.surfaceContainerHigh
                                        Behavior on color { ColorAnimation { duration: Motion.panel(140) } }
                                        Text {
                                            id: comboText
                                            anchors.centerIn: parent
                                            width: parent.width - 16
                                            elide: Text.ElideRight
                                            horizontalAlignment: Text.AlignHCenter
                                            text: kbRow.modelData.combo
                                            font.family: M3.font
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: kbRow.editing ? M3.primaryContainerText : M3.surfaceText
                                        }
                                    }
                                    Text {
                                        anchors.left: comboBadge.right
                                        anchors.leftMargin: 12
                                        anchors.right: editBtn.left
                                        anchors.rightMargin: 10
                                        y: 10
                                        height: 28
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                        text: kbRow.modelData.label + (kbRow.modelData.dup ? "   \u00b7 also bound elsewhere" : "")
                                        font.family: M3.font
                                        font.pixelSize: 12
                                        color: kbRow.modelData.dup ? M3.error : M3.surfaceVariantText
                                    }
                                    SettingsChip {
                                        id: editBtn
                                        anchors.right: parent.right
                                        anchors.rightMargin: 4
                                        y: 9
                                        visible: kbRow.modelData.editable
                                        label: kbRow.editing ? "Close" : "Edit"
                                        selected: kbRow.editing
                                        onClicked: root.beginEdit(kbRow.modelData)
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 8
                                        y: 10
                                        height: 28
                                        verticalAlignment: Text.AlignVCenter
                                        visible: !kbRow.modelData.editable
                                        text: "edit by hand"
                                        font.family: M3.font
                                        font.pixelSize: 11
                                        color: M3.surfaceVariantText
                                    }

                                    // inline editor
                                    Row {
                                        x: 4
                                        y: 52
                                        spacing: 6
                                        visible: kbRow.editing
                                        Repeater {
                                            model: root.modNames
                                            delegate: SettingsChip {
                                                required property string modelData
                                                label: modelData.charAt(0) + modelData.slice(1).toLowerCase()
                                                selected: root.edMods[modelData] === true
                                                onClicked: root.toggleMod(modelData)
                                            }
                                        }
                                        Rectangle {
                                            width: 150
                                            height: 32
                                            radius: Theme.r(12)
                                            color: M3.surfaceContainerHigh
                                            border.width: Preferences.bw(keyInput.activeFocus ? 1.5 : 0)
                                            border.color: M3.primary
                                            TextInput {
                                                id: keyInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 14
                                                anchors.rightMargin: 14
                                                verticalAlignment: TextInput.AlignVCenter
                                                clip: true
                                                selectByMouse: true
                                                font.family: M3.font
                                                font.pixelSize: 12
                                                color: M3.surfaceText
                                                text: root.edKey
                                                onTextEdited: root.edKey = text
                                                Keys.onReturnPressed: root.saveEdit(kbRow.modelData)
                                                Keys.onEnterPressed: root.saveEdit(kbRow.modelData)
                                            }
                                        }
                                        SettingsChip {
                                            label: "Save"
                                            selected: true
                                            enabled: root.edKey.trim() !== ""
                                            onClicked: root.saveEdit(kbRow.modelData)
                                        }
                                        onVisibleChanged: if (visible) keyInput.forceActiveFocus()
                                    }
                                    Text {
                                        x: 6
                                        y: 90
                                        visible: kbRow.editing
                                        text: "Type the key name: T, SPACE, comma, Left, F5, XF86AudioMute, mouse:272 \u2026"
                                        font.family: M3.font
                                        font.pixelSize: 11
                                        color: M3.surfaceVariantText
                                    }
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 1
                                        color: M3.outlineVariant
                                        opacity: 0.6
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- error toast (last failed ricectl call) -----------------------
                Rectangle {
                    id: toast
                    z: 6
                    readonly property bool shown: RiceSettings.error !== ""
                    anchors.horizontalCenter: content.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: shown ? 18 : 6
                    height: 36
                    width: Math.min(content.width, toastText.implicitWidth + 44)
                    radius: height / 2
                    color: M3.error
                    opacity: shown ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Motion.panel(160) } }
                    Behavior on anchors.bottomMargin {
                        NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                    }
                    Text {
                        id: toastText
                        anchors.centerIn: parent
                        width: parent.width - 28
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        text: RiceSettings.error
                        font.family: M3.font
                        font.pixelSize: 12
                        color: M3.errorText
                    }
                    MouseArea { anchors.fill: parent; onClicked: RiceSettings.error = "" }
                }
            }
        }
    }
}
