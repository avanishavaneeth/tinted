import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "../core"
import "../core/BarPosition.js" as BP
import "../core/Workspaces.js" as WS
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Scope {
    id: root
    // The edge the bar is on right now: Compact reads compactPosition (top/bottom only),
    // Spacious reads position (all four edges). Do Not Disturb and Focus show the Compact bar.
    readonly property string pos: BarSettings.activePosition
    // True only for the Spacious bar on a side edge. The Compact bar is always horizontal.
    readonly property bool vert: (!root.island && (pos === "left" || pos === "right"))
    // Compact bar (saved Compact style, Do Not Disturb or Focus). Kept under the name
    // `island` so every pill in this file refers to the same idea: one compact capsule.
    readonly property bool island: BarSettings.compact
    readonly property bool compactStyle: root.island
    // Live Hyprland workspaces for the indicators (policy lives in core/Workspaces.js):
    // every existing regular workspace in id order, plus the focused one; occupancy comes
    // from real toplevels so empty workspaces are shown dimmed instead of hidden. No fixed
    // count is ever pre-allocated: creating or closing workspaces changes this list.
    readonly property var wsModel: {
        const ws = []
        const src = Hyprland.workspaces ? Hyprland.workspaces.values : []
        for (let i = 0; i < src.length; i++) ws.push({ id: src[i].id })
        const occ = []
        const tops = Hyprland.toplevels ? Hyprland.toplevels.values : []
        for (let j = 0; j < tops.length; j++) {
            const tw = tops[j] ? tops[j].workspace : null
            if (tw && tw.id > 0) occ.push(tw.id)
        }
        const fid = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
        return WS.list(ws, occ, fid)
    }
    // Compact bar: a new track (or playback starting) briefly takes the clock's place inside
    // the same capsule. callLater folds the title and artist updates into one announcement.
    function announceTrack() { if (root.musicPlaying && root.hasTrack) root.showOverlay("track", 3500) }
    onTrackKeyChanged: Qt.callLater(root.announceTrack)
    onMusicPlayingChanged: Qt.callLater(root.announceTrack)
    // One set of colours for both styles: they come from the wallpaper theme (Colors / Theme).
    // panelAlpha comes from the Panel opacity slider (Transparency & Effects).
    readonly property color cPill: Theme.alpha(Theme.cBg, BarSettings.transparent ? BarSettings.panelAlpha : 1.0)
    readonly property color cText: Theme.cFg
    readonly property color cAccent: Colors.wallAccent
    readonly property bool shellShadows: BarSettings.shadows
    readonly property bool shellTransparent: BarSettings.transparent
    readonly property bool shellBlur: BarSettings.blur
    // Focus mode: the compact bar shows the time and workspaces only (no media, weather, battery,
    // notification dot, workspace / volume / track views, quick tray or click actions).
    readonly property bool timeOnly: Preferences.focusMode
    property bool quick: false
    // Do Not Disturb, Focus mode and a running focus timer keep the workspaces on the Compact bar.
    readonly property bool keepWs: root.island && (Preferences.dnd || Preferences.focusMode || FocusState.running)
    // Compact island: short-lived views that replace the clock after an event, then fade back.
    //   "ws"    workspace dots, the active one stretched into a numbered pill
    //   "vol"   speaker icon + volume percentage
    //   "track" title and artist of the song that just started
    property string overlay: ""
    property bool ready: false          // ignore the volume/track "changes" that happen while loading
    Timer { interval: 2500; running: true; onTriggered: root.ready = true }
    Timer { id: overlayTimer; onTriggered: root.overlay = "" }
    function showOverlay(kind, ms) {
        if (!root.island || !root.ready || root.timeOnly) return
        if (kind === "ws" && root.keepWs) return      // already on screen
        // The Compact bar is always horizontal, so the workspace marks and the volume row
        // both fit in the clock slot while they briefly stand in for the time.
        root.overlay = kind
        overlayTimer.interval = ms
        overlayTimer.restart()
    }
    property bool unread: false
    property string feedback: ""
    // Battery is shown only while charging or critically low (batLowPct or less, not plugged in).
    // It shows an icon (bolt / empty battery); hovering swaps the icon for the percentage.
    readonly property int batLowPct: 10
    readonly property int batPct: bat ? Math.round(bat.percentage * 100) : 0
    readonly property bool batLow: !!bat && bat.isLaptopBattery && !charging && batPct <= batLowPct
    readonly property bool batShown: !!bat && bat.isLaptopBattery && (charging || batLow)
    readonly property bool charging: bat && bat.isLaptopBattery && bat.state === UPowerDeviceState.Charging
    Timer { id: feedbackTimer; interval: 1500; onTriggered: root.feedback = "" }
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() {
            root.showOverlay("ws", 1500)
            layoutProc.running = true
        }
    }
    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumeChanged() { root.showOverlay("vol", 1500) }
        function onMutedChanged() { root.showOverlay("vol", 1500) }
    }
    Connections {
        target: BarSettings
        function onStyleChanged() {
            root.feedback = BarSettings.style === "island" ? "Compact bar" : "Spacious bar"
            feedbackTimer.restart()
        }
        function onPositionChanged() {
            if (BarSettings.compact) return   // the Spacious edge changed while the Compact bar is showing
            root.feedback = "Bar · " + BarSettings.activePosition
            feedbackTimer.restart()
        }
        function onCompactPositionChanged() {
            if (!BarSettings.compact) return
            root.feedback = "Bar · " + BarSettings.activePosition
            feedbackTimer.restart()
        }
    }
    Connections {
        target: Preferences
        function onModeChanged() {
            root.feedback = Preferences.mode
            feedbackTimer.restart()
        }
    }
    Process {
        id: notifProc
        command: ["qs", "-c", Quickshell.shellDir, "ipc", "call", "notifications", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { const a = JSON.parse(text).alt || ""; root.unread = a === "notification" } catch (e) { root.unread = false } }
        }
    }
    property string layoutName: ""
    property string prevLayoutName: ""
    property string layoutAnnounce: ""   // transient; LayoutPopup watches this
    property string obs: ""
    property string obsState: ""   // off | idle | recording | streaming | both | paused | vcam | running
    // Kanji numerals for workspace style "kanji"
    function toKanji(n) {
        const d = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        n = Math.floor(Number(n) || 0)
        if (n <= 0) return String(n)
        if (n === 10) return "十"
        if (n < 10) return d[n]
        if (n < 20) return "十" + (n === 10 ? "" : d[n - 10])
        if (n < 100) {
            const t = Math.floor(n / 10), o = n % 10
            return d[t] + "十" + (o ? d[o] : "")
        }
        // 100+ fallback to arabic to keep the bar readable
        return String(n)
    }
    // Black or white, whichever reads better on the given fill.
    function inkOn(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.55 ? "#000000" : "#ffffff" }
    function wsStyleName(v) { return v === "circles" || v === "sonic" ? "rings" : (v || "pills") }
    function workspaceLabel(id, st, on) {
        if (st === "kanji") return root.toKanji(id)
        if (st === "ghost") return on ? "󰊠" : "•"
        return String(id)
    }
    // Independent widget scales from Settings > Bar > Widget sizes (bar.json, 0.7..1.5).
    // Compact and Spacious keep separate scales, so resizing a widget in one style never
    // changes the other. `scaleOf` clamps to the same 0.7..1.5 range.
    function scaleOf(v) { return Math.max(0.7, Math.min(1.5, Number(v) || 1)) }
    // sWs is deliberately writable: the Behavior below animates it when the slider moves,
    // and QML rejects a Behavior on a read-only property.
    property real sWs: root.scaleOf(root.compactStyle ? BarSettings.compactWsScale : BarSettings.wsScale)
    readonly property real sArch: root.scaleOf(root.compactStyle ? BarSettings.compactArchScale : BarSettings.archScale)
    readonly property real sClock: root.scaleOf(root.compactStyle ? BarSettings.compactClockScale : BarSettings.clockScale)
    readonly property real sWx: root.scaleOf(root.compactStyle ? BarSettings.compactWeatherScale : BarSettings.weatherScale)
    readonly property real sObs: root.scaleOf(root.compactStyle ? BarSettings.compactObsScale : BarSettings.obsScale)
    readonly property real sIcon: root.scaleOf(root.compactStyle ? BarSettings.compactIconScale : BarSettings.iconScale)
    readonly property real sMenu: root.scaleOf(root.compactStyle ? BarSettings.compactMenuScale : BarSettings.menuScale)
    readonly property real sBat: root.scaleOf(root.compactStyle ? BarSettings.compactBatScale : BarSettings.batScale)
    // Changing a scale slides the capsules to their new size instead of jumping.
    Behavior on sWs { NumberAnimation { duration: Motion.bar(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedDecel } }
    // Where the layout-indicator button currently sits, in screen coordinates. The
    // LayoutPopup (its own overlay window further down) anchors to this rect, so the
    // popup visibly grows out of that icon — never out of the clock.
    property rect layoutAnchorRect: ({ x: 0, y: 0, width: 0, height: 0 })
    property int layoutAnchorGen: 0

    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: root.sink ? [root.sink] : [] }
    // Active music player: the one that is playing wins, otherwise the first player MPRIS
    // reports. Reading isPlaying inside the binding keeps it live when playback starts,
    // pauses, resumes or stops, and when the track changes.
    readonly property var player: {
        const ps = Mpris.players.values
        for (let i = 0; i < ps.length; i++) if (ps[i] && ps[i].isPlaying) return ps[i]
        return ps.length ? ps[0] : null
    }
    readonly property bool musicPlaying: root.player !== null && root.player.isPlaying === true
    readonly property string trackTitle: root.player && root.player.trackTitle ? String(root.player.trackTitle) : ""
    readonly property string trackArtist: root.player && root.player.trackArtist ? String(root.player.trackArtist) : ""
    readonly property string trackApp: root.player && root.player.identity ? String(root.player.identity) : ""
    readonly property bool hasTrack: root.player !== null && root.trackTitle !== ""
    // Changes on every track or player change so both bars can play their swap animation.
    readonly property string trackKey: root.trackApp + "|" + root.trackArtist + "|" + root.trackTitle
    readonly property var bat: UPower.displayDevice
    readonly property bool hasBat: !!bat && bat.ready && bat.isLaptopBattery
    SystemClock { id: clock; precision: SystemClock.Minutes }

    function ipc(target, fn, arg) {
        const cmd = ["qs", "-c", Quickshell.shellDir, "ipc", "call", target, fn]
        if (arg !== undefined) cmd.push(String(arg))
        Quickshell.execDetached(cmd)
    }
    // Step to the previous (-1) / next (+1) existing workspace; stops at the ends.
    function stepWorkspace(dir) {
        const v = Hyprland.workspaces.values.filter(w => w.id > 0).sort((a, b) => a.id - b.id)
        if (v.length === 0) return
        const f = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : v[0].id
        let i = v.findIndex(w => w.id === f)
        i = Math.max(0, Math.min(v.length - 1, (i < 0 ? 0 : i) + dir))
        root.activateWorkspace(v[i].id)
    }
    // Switch to (or create) a workspace.
    function activateWorkspace(id) {
        Quickshell.execDetached(WS.focusCommand(id))
    }
    function toggleLayout() {
        const next = (root.layoutName || '').toLowerCase().indexOf('master') >= 0 ? 'dwindle' : 'master'
        Quickshell.execDetached(['hyprctl', 'keyword', 'general:layout', next])
        root.layoutName = next
        root.layoutAnnounce = next
        root.showOverlay('layout', 1800)
    }
    // Cycle the edge of the bar that is showing: Compact flips top <-> bottom,
    // Spacious walks top -> right -> bottom -> left -> top. Rules live in core/BarPosition.js.
    function cycle() {
        BarSettings.cyclePosition()
    }
    IpcHandler {
        target: "bar"
        function cycle(): void { root.cycle() }
        // Explicit edge for scripts and keybindings. BarSettings.setPosition clamps the
        // Compact bar through core/BarPosition.js, so no caller can put it on a side edge.
        function position(edge: string): void { BarSettings.setPosition(edge) }
        function quick(): void { root.quick = !root.quick }
    }

    Process {
        id: layoutProc
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const name = JSON.parse(text).tiledLayout || ""
                    if (name && name !== root.layoutName) {
                        const had = root.layoutName !== ""
                        root.prevLayoutName = root.layoutName
                        root.layoutName = name
                        // Notify every bar instance; LayoutPopup watches layoutName
                        if (had)
                            root.layoutAnnounce = name
                    } else if (name) {
                        root.layoutName = name
                    }
                } catch (e) {}
            }
        }
    }
    Process {
        id: obsProc
        command: ["python3", Quickshell.shellDir + "/scripts/obs-control.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    root.obs = j.text || ""
                    root.obsState = j.state || (j.text ? "running" : "off")
                } catch (e) {
                    root.obs = ""
                    root.obsState = "off"
                }
            }
        }
    }
    Timer {
        interval: 1500; repeat: true; triggeredOnStart: true; running: BarSettings.enabled
        onTriggered: {
            layoutProc.running = true
            if (BarSettings.obsEnabled) obsProc.running = true
            else { root.obs = ""; root.obsState = "off" }
            if (root.island) notifProc.running = true
        }
    }

    component Label: Text {
        id: lbl
        // Optical centring (see inkShift). Turn off for rich text or anything measured oddly.
        property bool optical: true
        color: root.cText
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 13
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        // AlignVCenter / anchors.centerIn centre the font's *line box*, not the drawn ink,
        // so digits, capitals and CJK can sit a hair low or high depending on the font.
        // Measure the tight ink box (relative to the baseline, y negative = above it) and
        // slide the glyphs so the ink — not the line box — lands on the centre.
        // Nerd Font icons (Private Use Area) and multi-line/rich text are skipped: Qt clamps
        // the tight box's bottom to the baseline for glyphs drawn wholly above it, which
        // reports those icons too tall, and TextMetrics does not parse StyledText markup.
        readonly property bool opticalOk: text !== "" && textFormat === Text.PlainText
            && lineCount <= 1 && !/[\uE000-\uF8FF]|[\u{F0000}-\u{FFFFD}]/u.test(text)
        readonly property real inkShift: {
            if (!optical || !opticalOk) return 0
            const r = tm.tightBoundingRect
            if (!(r.height > 0) || !isFinite(lbl.baselineOffset) || lbl.baselineOffset <= 0 || lbl.height <= 0) return 0
            const inkMid = lbl.baselineOffset + r.y + r.height / 2
            const d = lbl.height / 2 - inkMid
            return Math.max(-2.5, Math.min(2.5, d))
        }
        TextMetrics { id: tm; font: lbl.font; text: lbl.text }
        transform: Translate { y: lbl.inkShift }
    }
    component Pill: Rectangle {
        default property alias content: flow.data
        property bool clickable: false
        // bare: a group of Btn items. The capsule only adds a 3 px inset, so each Btn's radius is
        // concentric with the capsule's (capsule radius - inset).
        property bool bare: false
        // Compact island needs four actions on one capsule. Other pills keep
        // the original immediate click/double-click behaviour.
        property bool multiClick: false
        property int tapCount: 0
        property int tapButton: 0
        signal clicked()
        signal doubleClicked()
        signal multiClicked(int count, int button)
        readonly property alias hovered: pillHover.hovered
        HoverHandler { id: pillHover }
        function resolveTap() {
            const c = tapCount
            const b = tapButton
            tapCount = 0
            if (multiClick) multiClicked(c, b)
            else if (c >= 2) doubleClicked()
            else clicked()
        }
        Timer { id: tapTimer; interval: 220; onTriggered: parent.resolveTap() }
        // Both bar styles share one capsule recipe: same fill, same hairline as every panel
        // (Surface.border), and a state layer so hovered / pressed capsules respond.
        // Vertical capsules span the full 32 px interior of the 42 px bar so they sit centred.
        implicitWidth: root.vert ? 32 : flow.implicitWidth + (bare ? 6 : (root.island ? 26 : 24))
        implicitHeight: root.vert ? flow.implicitHeight + (bare ? 6 : 16) : (root.island ? 30 : 32)
        radius: Theme.circle(Math.min(width, height))
        // The capsule's surface grows out of the screen edge the bar is on.
        // Pop off: the capsule floats as a plain rounded surface.
        color: "transparent"
        Rectangle {
            visible: Motion.dock < 1
            opacity: 1 - Motion.dock
            anchors.fill: parent
            radius: parent.radius
            color: root.cPill
            layer.enabled: root.shellShadows && visible
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: "#000000"
                shadowOpacity: Math.min(0.22, BarSettings.shadowOpacity * 0.35)
                shadowBlur: Math.max(0.35, BarSettings.shadowSize * 0.55)
                shadowVerticalOffset: 2
                autoPaddingEnabled: true
            }
        }
        readonly property real inset: root.island ? 6 : 5   // gap between barBody and the screen edge
        DockShape {
            visible: Motion.dock > 0
            opacity: Motion.dock
            edge: root.pos
            x: root.pos === "left" ? -parent.inset : root.pos === "right" ? 0 : -shoulder
            y: root.pos === "top" ? -parent.inset : root.pos === "bottom" ? 0 : -shoulder
            bodyWidth: parent.width + (side ? parent.inset : 0)
            bodyHeight: parent.height + (side ? 0 : parent.inset)
            radius: Theme.r(15)
            color: root.cPill
            layer.enabled: root.shellShadows && visible
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: "#000000"
                shadowOpacity: Math.min(0.22, BarSettings.shadowOpacity * 0.35)
                shadowBlur: Math.max(0.35, BarSettings.shadowSize * 0.55)
                shadowVerticalOffset: root.pos === "bottom" ? -2 : 2
                autoPaddingEnabled: true
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.cText
            opacity: parent.clickable ? (area.pressed ? 0.12 : (area.containsMouse ? 0.07 : 0)) : 0
            Behavior on opacity { NumberAnimation { duration: Motion.bar(120) } }
        }
        Layout.alignment: Qt.AlignCenter
        Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on implicitHeight { NumberAnimation { duration: Motion.bar(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        MouseArea {
            id: area
            anchors.fill: parent
            enabled: parent.clickable
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: e => {
                if (!parent.multiClick) { parent.clicked(); return }
                parent.tapButton = e.button
                parent.tapCount = e.button === Qt.MiddleButton ? 1 : parent.tapCount + 1
                tapTimer.restart()
            }
            onDoubleClicked: e => { if (!parent.multiClick) parent.doubleClicked() }
        }
        GridLayout {
            id: flow
            anchors.centerIn: parent
            flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vert ? -1 : 1
            columns: root.vert ? 1 : -1
            rowSpacing: bare ? 2 : 6; columnSpacing: bare ? 2 : 6
        }
    }
    component Icon: Label {
        signal clicked()
        Layout.alignment: Qt.AlignCenter
        Layout.minimumWidth: 18 * root.sIcon
        font.pixelSize: 13 * root.sIcon
        opacity: iconArea.containsMouse ? 1 : 0.8
        Behavior on opacity { NumberAnimation { duration: Motion.bar(120) } }
        MouseArea { id: iconArea; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }
    // Workspace marks (Compact overlay view): one indicator per existing Hyprland workspace,
    // generated from root.wsModel in the bar's workspace style. New indicators animate in,
    // removed ones animate out, the rest glide to their new slot (ListView displaced
    // transition) and the focused marker stretches in place. Empty existing workspaces stay
    // visible but dimmed.
    component WsMarks: ListView {
        id: wsm
        // numbered: always show which workspace is which, whatever style is chosen
        property bool numbered: false
        readonly property string chosen: root.wsStyleName(BarSettings.workspaceStyle)
        readonly property string st: numbered && chosen !== "kanji" && chosen !== "rings" ? "numbers" : chosen
        readonly property bool glyphs: st === "numbers" || st === "ghost" || st === "kanji"
        orientation: ListView.Horizontal
        layoutDirection: ListView.LeftToRight
        spacing: st === "dots" || st === "rings" ? 6 : 4
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        implicitWidth: Math.max(1, contentWidth)
        implicitHeight: 20
        model: root.wsModel
        WsGlide {
            model: root.wsModel; st: wsm.st; unit: root.sWs; gap: wsm.spacing; cross: 10
            accent: root.cAccent; textColor: root.cText
        }
        delegate: Item {
            id: dotCell
            required property var modelData
            readonly property int wsId: modelData.id
            readonly property bool on: modelData.focused === true
            readonly property bool occupied: modelData.occupied === true
            readonly property string st: wsm.st
            readonly property bool isGhost: st === "ghost"
            readonly property bool isNum: st === "numbers" || st === "kanji"
            readonly property bool isRing: st === "rings" || st === "sonic"
            readonly property bool isShape: isRing || st === "circles" || st === "squares" || st === "bubbles"
            readonly property bool isDots: st === "dots"
            readonly property bool isPill: !isDots && !isShape && !isNum && !isGhost
            // Uniform slot per indicator style: the slot width never changes with focus, so
            // the row stays put; the mark inside it can breathe. Every style except the tiny
            // dots shows its workspace number (1..N) centred inside the mark.
            width: (isDots ? (on ? 18 : 8)
                 : isRing ? (on ? 26 : 14)
                 : isShape ? 22
                 : isNum ? (st === "kanji" && wsId > 10 ? 30 : 22)
                 : isGhost ? (on ? 28 : 17)
                 : (on ? 24 : 8)) * root.sWs
            height: 20
            // Diameter/size of the visible mark inside the slot.
            readonly property real markD: (isDots ? 8
                 : isRing ? 14
                 : st === "squares" ? 16
                 : isShape ? 19
                 : isGhost ? (on ? 22 : 17)
                 : isNum ? 20
                 : 8) * root.sWs
            Behavior on width { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Rectangle {
                id: dot
                anchors.centerIn: parent
                // Dots stretch into a short pill when focused; pills are the slot; every
                // other mark is a centred circle/square of markD.
                width: (dotCell.isDots || dotCell.isPill) ? dotCell.width : dotCell.markD
                height: dotCell.markD
                radius: dotCell.st === "squares" ? 3 : height / 2
                // the focused mark is drawn by WsGlide
                color: dotCell.on || dotCell.isRing ? "transparent"
                     : dotCell.isPill ? Theme.alpha(root.cText, 0.30)
                     : (dotCell.isDots || dotCell.isShape) ? Theme.alpha(root.cText, 0.22)
                     : "transparent"
                border.width: dotCell.isRing && !dotCell.on ? 2 : 0
                border.color: Theme.alpha(root.cText, 0.40)
                opacity: dotCell.occupied || dotCell.on ? 1 : 0.45
                Behavior on height { NumberAnimation { duration: Motion.bar(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on color { ColorAnimation { duration: Motion.bar(200) } }
                Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                Label {
                    anchors.centerIn: parent
                    visible: dotCell.isNum || dotCell.isGhost
                    text: root.workspaceLabel(dotCell.wsId, dotCell.st, dotCell.on)
                    font.bold: dotCell.on || dotCell.isShape
                    font.pixelSize: (dotCell.isGhost ? (dotCell.on ? 15 : 11)
                        : dotCell.isShape ? 9
                        : 11) * root.sWs
                    // Rings are hollow: the focused number is drawn in the accent itself.
                    color: dotCell.on ? (dotCell.isRing ? root.cAccent : root.inkOn(root.cAccent))
                         : Theme.alpha(root.cText, dotCell.isGhost ? 0.45 : (dotCell.isShape ? 0.72 : 0.65))
                    Behavior on color { ColorAnimation { duration: Motion.bar(200) } }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    anchors.topMargin: -9; anchors.bottomMargin: -9
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activateWorkspace(dotCell.wsId)
                }
            }
        }
    }
    // Thin separator between items that share one capsule.
    component Divider: Rectangle {
        Layout.alignment: Qt.AlignCenter
        Layout.leftMargin: root.vert ? 0 : 3; Layout.rightMargin: root.vert ? 0 : 3
        Layout.topMargin: root.vert ? 3 : 0; Layout.bottomMargin: root.vert ? 3 : 0
        implicitWidth: root.vert ? 14 : 1
        implicitHeight: root.vert ? 1 : 14
        color: Theme.alpha(root.cText, 0.14)
    }
    // One button inside a bare Pill: borderless, hover / pressed state layer, 26 px tall.
    component Btn: Rectangle {
        id: btn
        default property alias content: row.data
        property bool clickable: true
        property bool active: false
        signal clicked()
        Layout.alignment: Qt.AlignCenter
        implicitWidth: root.vert ? 26 : row.implicitWidth + 20
        implicitHeight: root.vert ? row.implicitHeight + 14 : 26
        radius: Theme.circle(Math.min(width, height))
        color: Theme.alpha(root.cText, btnArea.pressed && clickable ? 0.16 : (active ? 0.14 : (btnArea.containsMouse && clickable ? 0.08 : 0)))
        Behavior on color { ColorAnimation { duration: Motion.bar(120) } }
        Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        MouseArea {
            id: btnArea
            anchors.fill: parent
            enabled: btn.clickable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
        GridLayout {
            id: row
            anchors.centerIn: parent
            flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vert ? -1 : 1
            columns: root.vert ? 1 : -1
            rowSpacing: 6; columnSpacing: 6
        }
    }

    // ── Reserve the bar's strip for tiled windows ──
    // One thin transparent panel per screen, anchored to the active edge like the bar used to
    // be, so the compositor keeps reserving gap space for the bar. It takes no input (empty
    // Region mask) and draws nothing; the visible bar is the animated fullscreen window below.
    Variants {
        model: BarSettings.enabled ? Quickshell.screens : []
        PanelWindow {
            required property var modelData
            screen: modelData
            color: "transparent"
            WlrLayershell.namespace: "quickshell:bar-exclusion"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors {
                top: root.pos !== "bottom"
                bottom: root.pos !== "top"
                left: root.pos !== "right"
                right: root.pos !== "left"
            }
            implicitWidth: 42
            implicitHeight: 42
            mask: Region { item: null }
        }
    }

    Variants {
        model: BarSettings.enabled ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            color: "transparent"
            WlrLayershell.namespace: "quickshell:bar"
            // The visible bar lives in a fullscreen, input-masked layer surface and moves as ONE
            // element: `barSurface` animates its x/y/width/height between edges, so a position
            // change glides across the screen instead of swapping windows. Input is limited to
            // the bar itself (Region mask), so the rest of the screen stays clickable. The
            // reserved strut that keeps tiled windows clear of the bar is the sibling
            // "quickshell:bar-exclusion" window above, which follows the active edge.
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            mask: Region { item: barSurface }
            // adapts to the screen: small screens drop the wide extras
            readonly property bool narrow: modelData.width < 1300

            // Screen-space rect of any item inside the bar window. The window itself is
            // fullscreen with its origin at the screen origin; barSurface carries the edge
            // offset, so mapping to the scene already yields screen coordinates and overlays
            // (popup, drawers) land on the right item on every edge.
            function itemScreenRect(item) {
                const p = item.mapToItem(null, 0, 0)
                return Qt.rect(p.x, p.y, item.width, item.height)
            }

            // where the clock drawer and wallpaper picker morph out of (screen coordinates)
            function publish() {
                if (clockPill.width <= 0) return
                const r = itemScreenRect(clockPill)
                PanelSwitcher.register("bar", { x: r.x, y: r.y, w: r.width, h: r.height, screen: screen.name })
            }
            Timer { interval: 500; running: true; repeat: true; onTriggered: if (PanelSwitcher.active === "") win.publish() }

            // Left x1: Clock Drawer · Left x2: Shell Settings · Middle: Power Menu · Left x3: quick tray
            function handleTap(count, button) {
                if (root.timeOnly) return
                if (button === Qt.MiddleButton) { root.ipc("powermenu", "toggle"); return }
                if (count === 1) { win.publish(); root.ipc("clockdrawer", "toggle") }
                else if (count === 2) { win.publish(); root.ipc("settings", "toggle") }
                else root.quick = !root.quick
            }

            // One continuous bar element. Its geometry is derived from the active edge and
            // animated with retargetable curves on x, y, width and height sharing one timing:
            //   top/bottom  full-width 42 px strip, slides vertically
            //   left/right  full-height 42 px column, slides horizontally
            //   corner to corner (top <-> right ...) the rectangle morphs while holding the edge
            // Changing edge mid-flight simply retargets the running animations from the current
            // visual state (Behaviour animations start from the present value), so interruptions
            // never jump, duplicate or flicker. Layout inside follows root.vert during the move.
            Item {
                id: barSurface
                readonly property real targetW: root.vert ? 42 : win.width
                readonly property real targetH: root.vert ? win.height : 42
                width: targetW
                height: targetH
                x: root.pos === "right" ? win.width - width : 0
                y: root.pos === "bottom" ? win.height - height : 0
                Behavior on x { NumberAnimation { duration: Motion.bar(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on y { NumberAnimation { duration: Motion.bar(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on width { NumberAnimation { duration: Motion.bar(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on height { NumberAnimation { duration: Motion.bar(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

            Item {
                id: barBody
                anchors.fill: parent
                anchors.margins: root.island ? 6 : 5   // spacious capsules are 32 px tall inside the same 42 px bar
                // Soft entrance once the shell is up; also the cross-fade when a capsule changes shape.
                opacity: root.ready ? 1 : 0
                Behavior on opacity {
                    NumberAnimation { duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedDecel }
                }

                // ── start ──  one capsule: launcher | workspaces | now playing
                GridLayout {
                    visible: !root.island
                    x: root.vert || !BarSettings.slide ? 0 : 10; y: root.vert && BarSettings.slide ? 10 : 0   // room for the shoulder
                    flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
                    rows: root.vert ? -1 : 1
                    columns: root.vert ? 1 : -1
                    Pill {
                        bare: true
                        Btn {
                            onClicked: Quickshell.execDetached(["bash", Quickshell.env("HOME") + "/.config/hypr/Scripts/launcher.sh", "drun"])
                            Item {
                                Layout.alignment: Qt.AlignCenter
                                implicitWidth: 18 * root.sArch; implicitHeight: 18 * root.sArch
                                Image {
                                    id: archLogo
                                    anchors.fill: parent
                                    source: "file:///run/current-system/sw/share/icons/hicolor/scalable/apps/nix-snowflake.svg"
                                    sourceSize.width: 36; sourceSize.height: 36
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                    // Tint with dynamic Matugen accent so the logo tracks wallpaper theme
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.cAccent
                                    }
                                }
                            }
                        }
                        Divider {}
                        // Workspaces: generated from the live Hyprland list (root.wsModel), never
                        // from a fixed count. New indicators fade/scale in, removed ones fade out
                        // and the rest glide to their slot; the focused marker stretches in place.
                        // Empty existing workspaces stay visible but dimmed. Scroll to step.
                        ListView {
                            id: wsFull
                            readonly property string wsStyle: root.wsStyleName(BarSettings.workspaceStyle)
                            readonly property bool isGhost: wsStyle === "ghost"
                            readonly property bool isShape: wsStyle === "circles" || wsStyle === "squares" || wsStyle === "rings" || wsStyle === "bubbles" || wsStyle === "sonic"
                            Layout.alignment: Qt.AlignCenter
                            readonly property bool isDots: wsStyle === "dots"
                            readonly property bool isPill: !isDots && !isShape && wsStyle !== "numbers" && wsStyle !== "kanji" && !isGhost
                            orientation: root.vert ? ListView.Vertical : ListView.Horizontal
                            layoutDirection: root.vert ? ListView.TopToBottom : ListView.LeftToRight
                            spacing: isDots || wsStyle === "rings" ? 6 : 4
                            interactive: false
                            boundsBehavior: Flickable.StopAtBounds
                            implicitWidth: root.vert ? 26 * root.sWs : Math.max(1, contentWidth)
                            implicitHeight: root.vert ? Math.max(1, contentHeight) : 26 * root.sWs
                            model: root.wsModel
                            WsGlide {
                                model: root.wsModel; st: wsFull.wsStyle; vert: root.vert
                                unit: root.sWs; gap: wsFull.spacing; cross: 13 * root.sWs
                                accent: root.cAccent; textColor: root.cText
                            }
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                property real acc: 0
                                onWheel: e => {
                                    acc += e.angleDelta.y
                                    if (Math.abs(acc) < 120) return
                                    root.stepWorkspace(acc > 0 ? -1 : 1)
                                    acc = 0
                                }
                            }
                            delegate: Item {
                                id: wsDot
                                required property var modelData
                                readonly property int wsId: modelData.id
                                readonly property bool on: modelData.focused === true
                                readonly property bool occupied: modelData.occupied === true
                                readonly property string wsStyle: wsFull.wsStyle
                                readonly property bool isGhost: wsFull.isGhost
                                readonly property bool isShape: wsFull.isShape
                                readonly property bool isDots: wsFull.isDots
                                readonly property bool isPill: wsFull.isPill
                                readonly property bool isRing: wsStyle === "rings" || wsStyle === "sonic"
                                // Uniform slot per workspace in both orientations (scaled by wsScale
                                // alone): the marker is centred inside it, so the layout never shifts
                                // when the active workspace changes.
                                readonly property real slotW: (root.vert ? 26
                                    : isDots ? (on ? 18 : 8)
                                    : isRing ? (on ? 26 : 14)
                                    : isShape ? 22
                                    : wsStyle === "numbers" ? 22
                                    : wsStyle === "kanji" ? (wsId > 10 ? 30 : 22)
                                    : isGhost ? (on ? 28 : 17)
                                    : (on ? 24 : 8)) * root.sWs
                                readonly property real slotH: (root.vert
                                    ? (isDots ? (on ? 18 : 8) : isRing ? (on ? 26 : 14) : isPill ? (on ? 24 : 8) : 22)
                                    : 26) * root.sWs
                                // Diameter/size of the visible mark inside the slot.
                                readonly property real markD: (isDots ? 8
                                    : isRing ? 14
                                    : wsStyle === "squares" ? 16
                                    : isShape ? 19
                                    : isGhost ? (on ? 22 : 17)
                                    : (wsStyle === "numbers" || wsStyle === "kanji") ? 20 : isPill ? 8 : 20) * root.sWs
                                width: slotW
                                height: slotH
                                Behavior on width { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on height { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Rectangle {
                                    id: wsMark
                                    anchors.centerIn: parent
                                    // Dots and pills stretch along the bar axis; every other mark is a
                                    // centred circle/square showing its workspace number.
                                    width: (isDots || isPill) ? (root.vert ? markD : wsDot.width) : markD
                                    height: (isDots || isPill) ? (root.vert ? wsDot.height : markD) : markD
                                    radius: wsStyle === "squares" ? 3 : height / 2
                                    // the focused mark is drawn by WsGlide
                                    color: on || isRing ? "transparent"
                                        : isPill ? Theme.alpha(root.cText, wsHover.hovered ? 0.50 : 0.30)
                                        : isDots || isShape ? Theme.alpha(root.cText, wsHover.hovered ? 0.45 : 0.22)
                                        : Theme.alpha(root.cText, wsHover.hovered ? 0.10 : 0)
                                    border.width: isRing && !on ? 2 : 0
                                    border.color: Theme.alpha(root.cText, 0.40)
                                    // Empty existing workspaces stay visible but dimmed.
                                    opacity: wsDot.occupied || on ? 1 : 0.45
                                    Behavior on color { ColorAnimation { duration: Motion.bar(200) } }
                                    Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                                    Behavior on width { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on height { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Label {
                                        anchors.centerIn: parent
                                        visible: wsDot.wsStyle === "numbers" || wsDot.wsStyle === "kanji" || wsDot.isGhost
                                        text: root.workspaceLabel(wsDot.wsId, wsDot.wsStyle, on)
                                        font.bold: on || wsDot.isShape
                                        font.pixelSize: (wsDot.isGhost ? (on ? 15 : 11)
                                            : wsDot.isShape ? 9
                                            : 11) * root.sWs
                                        // Rings are hollow: the focused number is drawn in the accent itself.
                                        color: on ? (wsDot.isRing ? root.cAccent : root.inkOn(root.cAccent))
                                             : Theme.alpha(root.cText, wsDot.isGhost ? 0.45 : (wsDot.isShape ? 0.72 : 0.65))
                                        Behavior on color { ColorAnimation { duration: Motion.bar(200) } }
                                    }
                                    MouseArea {
                                        id: dotArea
                                        anchors.fill: parent
                                        anchors.margins: -3
                                        anchors.topMargin: -9; anchors.bottomMargin: -9
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.RightButton) { root.ipc("settings", "page", "bar"); return }
                                            root.activateWorkspace(wsDot.wsId)
                                        }
                                    }
                                    HoverHandler { id: wsHover }
                                }
                            }
                        }
                        Divider { visible: nowPlaying.visible }
                        // Now playing (Spacious bar): always live while a player reports a track.
                        // MPRIS is reactive, so the title, artist and play state follow playback,
                        // pauses and track changes with no polling; track changes replay a small
                        // fade/slide on the text block. Vertical bars show the music glyph only.
                        Btn {
                            id: nowPlaying
                            readonly property bool shown: !root.island && root.hasTrack && (root.vert || !win.narrow)
                            visible: shown
                            onClicked: root.ipc("musicwidget", "toggle")
                            Item {
                                id: npContent
                                Layout.alignment: Qt.AlignCenter
                                implicitWidth: root.vert ? 18 * root.sIcon : npRow.implicitWidth
                                implicitHeight: 18
                                opacity: 1
                                Row {
                                    id: npRow
                                    visible: !root.vert
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Label {
                                        anchors.verticalCenter: parent.verticalCenter
                                        font.pixelSize: Math.round(13 * root.sIcon)
                                        color: root.musicPlaying ? root.cAccent : root.cText
                                        opacity: root.musicPlaying ? 1 : 0.6
                                        text: root.musicPlaying ? "󰏤" : "󰐊"
                                        Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                                        Behavior on color { ColorAnimation { duration: Motion.bar(200) } }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, 190)
                                        elide: Text.ElideRight
                                        color: root.cText
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: Math.round(12 * root.sIcon)
                                        text: (root.trackArtist !== "" ? root.trackArtist + " — " : "") + root.trackTitle
                                        // Paused tracks stay readable but recede a little.
                                        opacity: root.musicPlaying ? 0.92 : 0.55
                                        Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                                    }
                                }
                                Label {
                                    anchors.centerIn: parent
                                    visible: root.vert
                                    font.pixelSize: Math.round(14 * root.sIcon)
                                    color: root.musicPlaying ? root.cAccent : root.cText
                                    opacity: root.musicPlaying ? 1 : 0.6
                                    text: root.musicPlaying ? "󰝚" : "󰝛"
                                    Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                                }
                                // Track / player change: brief fade + nudge in the reading direction.
                                SequentialAnimation {
                                    id: npSwap
                                    NumberAnimation { target: npContent; property: "opacity"; to: 0; duration: Motion.bar(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                    PropertyAction { target: npContent; property: "x"; value: 6 }
                                    ParallelAnimation {
                                        NumberAnimation { target: npContent; property: "opacity"; to: 1; duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedDecel }
                                        NumberAnimation { target: npContent; property: "x"; to: 0; duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedDecel }
                                    }
                                }
                                Connections {
                                    target: root
                                    function onTrackKeyChanged() { if (root.hasTrack) npSwap.restart() }
                                }
                            }
                        }
                    }
                }

                // ── center (or the whole island) ──
                Pill {
                    id: clockPill
                    anchors.centerIn: parent
                    clickable: true
                    multiClick: true
                    opacity: PanelSwitcher.active === "clockdrawer" ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Motion.bar(200) } }
                    onMultiClicked: (c, b) => win.handleTap(c, b)
                    Timer { interval: 5000; running: root.island && root.quick && !clockPill.hovered; onTriggered: root.quick = false }

                    // Clock, media, workspace, layout and notification state.
                    Item {
                        visible: !(root.island && root.quick)
                        Layout.alignment: Qt.AlignCenter
                        implicitWidth: contentRow.implicitWidth
                        implicitHeight: Math.max(20, contentRow.implicitHeight)
                        Row {
                            id: contentRow
                            anchors.centerIn: parent
                            // Vertical Compact capsules are only 32 px wide, so tighten the gap there.
                            spacing: root.vert ? 4 : 6

                            // Music indicator (compact bar): three small bars that dance only while
                            // music is actually playing; hidden when paused, stopped or no player.
                            Item {
                                id: eq
                                // Row does not centre its children vertically — anchor each one to the
                                // row's mid-line so icons, marks and the stacked clock share one axis.
                                anchors.verticalCenter: parent.verticalCenter
                                readonly property bool shown: root.island && !root.timeOnly && root.musicPlaying
                                readonly property bool playing: root.musicPlaying
                                visible: opacity > 0.01
                                opacity: shown ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                implicitWidth: shown ? 14 : 0
                                implicitHeight: 20
                                Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Repeater {
                                    model: 3
                                    Rectangle {
                                        id: bar
                                        required property int index
                                        property real level: 0.3
                                        x: index * 5; width: 3; radius: 1.5
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 3 + level * 11
                                        color: root.cAccent
                                        Connections { target: eq; function onPlayingChanged() { if (!eq.playing) bar.level = 0.3 } }
                                        Behavior on level { enabled: !eq.playing; NumberAnimation { duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        SequentialAnimation on level {
                                            running: eq.visible && eq.playing && !Preferences.reducedMotion
                                            loops: Animation.Infinite
                                            NumberAnimation { to: 1.0; duration: Motion.loop(380 + bar.index * 130); easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 0.2; duration: Motion.loop(420 + bar.index * 90); easing.type: Easing.InOutSine }
                                        }
                                    }
                                }
                            }

                            // Which quiet mode is on; a running focus timer shows its countdown.
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.keepWs && !root.quick
                                color: root.cAccent
                                font.bold: true
                                font.pixelSize: Math.round(12 * root.sClock)
                                text: FocusState.running
                                    ? (Preferences.dnd ? "󰂛 " : "") + (FocusState.isFocus ? "󱎫 " : "󰅶 ") + FocusState.display
                                    : Preferences.dnd ? "󰂛 DND" : "󰓾 Focus"
                            }

                            // One slot, several views. The clock is the default; after a workspace
                            // switch or volume change one of the other views cross-fades in, the slot
                            // glides to its width, and after a moment the clock returns. A new track is
                            // announced here too.
                            Item {
                                id: swap
                                anchors.verticalCenter: parent.verticalCenter
                                // style/mode feedback text lives on the clock label, so it wins
                                readonly property bool hasFeedback: root.feedback !== "" || Preferences.feedback !== ""
                                readonly property string mode: root.island && !hasFeedback ? root.overlay : ""
                                // The stacked clock is the Spacious clock face on left/right bars;
                                // the Compact bar is always horizontal.
                                readonly property bool stackedTime: root.vert
                                readonly property bool stackedShown: mode === "" && stackedTime
                                implicitWidth: mode === "ws" ? wsView.implicitWidth
                                             : mode === "layout" ? layoutView.implicitWidth
                                             : mode === "vol" ? volView.implicitWidth
                                             : mode === "track" ? trackView.width
                                             : stackedShown ? mainVerticalTime.implicitWidth : mainLabel.width
                                implicitHeight: Math.max(20, stackedShown ? mainVerticalTime.implicitHeight : mainLabel.implicitHeight)
                                Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                            // Stacked clock: hour on top, minutes under it, AM/PM at the bottom in
                            // 12-hour mode (hidden in 24-hour). Uses the system 12/24-hour setting
                            // through Preferences. Each line is centred on the column's axis.
                            // Vertical bars have room for larger type; horizontal Compact capsules
                            // are only 34 px tall, so there it uses tighter fixed line heights.
                            Column {
                                id: mainVerticalTime
                                anchors.centerIn: parent
                                readonly property bool roomy: root.vert
                                spacing: roomy ? Math.round(1 * root.sClock) : 0
                                opacity: swap.stackedShown ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    font.pixelSize: Math.round((mainVerticalTime.roomy ? 14 : 11) * root.sClock)
                                    font.bold: root.island
                                    lineHeightMode: mainVerticalTime.roomy ? Text.ProportionalHeight : Text.FixedHeight
                                    lineHeight: 1.05
                                    text: Preferences.hourNumber(clock.date)
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    font.pixelSize: Math.round((mainVerticalTime.roomy ? 14 : 11) * root.sClock)
                                    font.bold: root.island
                                    lineHeightMode: mainVerticalTime.roomy ? Text.ProportionalHeight : Text.FixedHeight
                                    lineHeight: mainVerticalTime.roomy ? 0 : font.pixelSize
                                    text: Preferences.minutes(clock.date)
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    visible: !Preferences.clock24h
                                    font.pixelSize: Math.round((mainVerticalTime.roomy ? 9 : 7) * root.sClock)
                                    font.bold: true
                                    lineHeightMode: mainVerticalTime.roomy ? Text.ProportionalHeight : Text.FixedHeight
                                    lineHeight: mainVerticalTime.roomy ? 0 : font.pixelSize
                                    color: Theme.alpha(root.cText, 0.62)
                                    text: Preferences.ampm(clock.date)
                                }

                            }

                            Label {
                                id: mainLabel
                                transform: Translate { y: (1 - mainLabel.opacity) * 9 }
                                anchors.centerIn: parent
                                // StyledText markup: TextMetrics cannot measure it, so no ink shift.
                                optical: false
                                // Horizontal bars use this label for the clock; in Compact it also
                                // carries transient style/mode feedback text. Spacious left/right
                                // bars use the stacked clock instead.
                                opacity: swap.mode === "" && !swap.stackedTime ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                font.bold: root.island
                                textFormat: Text.StyledText
                                font.pixelSize: 13 * root.sClock
                                width: Math.min(implicitWidth, win.narrow ? 240 : 420)
                                elide: Text.ElideRight
                                text: root.island && (root.feedback !== "" || Preferences.feedback !== "")
                                    ? (root.feedback !== "" ? root.feedback : Preferences.feedback)
                                    : root.island
                                    ? (Preferences.clock24h ? "<b>" + Preferences.time(clock.date) + "</b>"
                                        : "<b>" + Preferences.shortTime(clock.date) + "</b><font size=\"1\" color=\"" + Theme.alpha(root.cText, 0.6).toString() + "\"> " + Preferences.ampm(clock.date) + "</font>")
                                    : "<b>" + (Preferences.clock24h ? Preferences.time(clock.date)
                                            : Preferences.shortTime(clock.date) + "<font size=\"1\"> " + Preferences.ampm(clock.date) + "</font>")
                                        + "</b><font color=\"" + Theme.alpha(root.cText, 0.6).toString() + "\">&nbsp; ·&nbsp; " + Qt.formatDateTime(clock.date, "ddd, d MMM") + "</font>"
                            }

                            // Workspace overlay (Compact bar): a brief run of marks after a switch,
                            // standing in for the clock for a moment and then fading back.
                            WsMarks {
                                id: wsView
                                transform: Translate { y: (1 - wsView.opacity) * 9 }
                                anchors.centerIn: parent
                                opacity: swap.mode === "ws" ? 1 : 0
                                scale: swap.mode === "ws" ? 1 : 0.9
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on scale { NumberAnimation { duration: Motion.bar(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            }

                        Item {
                            id: layoutView
                            transform: Translate { y: (1 - layoutView.opacity) * 9 }
                            anchors.centerIn: parent
                            implicitWidth: 24 * root.sMenu
                            implicitHeight: 18 * root.sMenu
                            opacity: swap.mode === "layout" ? 1 : 0
                            scale: swap.mode === "layout" ? 1.0 : 0.85
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.bar(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on scale { NumberAnimation { duration: Motion.bar(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Label {
                                anchors.centerIn: parent
                                font.pixelSize: Math.round(14 * root.sMenu)
                                color: root.cAccent
                                text: "󰕰"
                                rotation: root.layoutName.toLowerCase().indexOf("master") >= 0 ? 90 : 0
                                Behavior on rotation { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            }
                        }

                            // Now playing: title and artist slide in where the clock was.
                            Text {
                                id: trackView
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, 240)
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: root.cText
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: Math.round(12 * root.sClock)
                                text: root.trackTitle + (root.trackArtist !== "" ? "  ·  " + root.trackArtist : "")
                                opacity: swap.mode === "track" ? 1 : 0
                                visible: opacity > 0.01
                                transform: Translate { y: (1 - trackView.opacity) * 14 }
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            }

                            // Volume: speaker icon + percentage.
                            Row {
                                id: volView
                                transform: Translate { y: (1 - volView.opacity) * 9 }
                                anchors.centerIn: parent
                                spacing: 8
                                opacity: swap.mode === "vol" ? 1 : 0
                                scale: swap.mode === "vol" ? 1 : 0.92
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on scale { NumberAnimation { duration: Motion.bar(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                readonly property real level: root.sink && root.sink.audio ? root.sink.audio.volume : 0
                                readonly property bool muted: !!(root.sink && root.sink.audio && root.sink.audio.muted)
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: Math.round(14 * root.sClock)
                                    color: Theme.alpha(root.cText, 0.75)
                                    text: volView.muted ? "󰝟" : volView.level < 0.34 ? "󰕿" : volView.level < 0.67 ? "󰖀" : "󰕾"
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.bold: true; font.pixelSize: Math.round(14 * root.sClock)
                                    text: volView.muted ? "Muted" : Math.round(volView.level * 100) + "%"
                                }
                            }

                            }

                            // Quiet modes: a divider, then numbered workspaces.
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.keepWs && !root.quick
                                width: 1; height: 16
                                color: Theme.alpha(root.cText, 0.25)
                            }
                            WsMarks {
                                numbered: true
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.keepWs && !root.quick
                            }

                            // Battery (compact bar): only while charging or critically low. An icon at
                            // rest (bolt / empty battery); hover shows the percentage instead.
                            Item {
                                id: batCompact
                                anchors.verticalCenter: parent.verticalCenter
                                readonly property bool shown: root.island && !root.vert && !root.timeOnly && root.batShown
                                readonly property color tint: root.batLow ? Theme.cDanger : root.cAccent
                                visible: opacity > 0.01
                                opacity: shown ? 1 : 0
                                // The slot is as wide as the wider of the two faces, so the swap on hover
                                // never resizes the capsule or moves the pointer out from under itself.
                                implicitWidth: shown ? Math.max(batIcon.implicitWidth, batText.implicitWidth) : 0
                                implicitHeight: 20
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Label {
                                    id: batIcon
                                    anchors.centerIn: parent
                                    font.pixelSize: Math.round(13 * root.sBat)
                                    font.bold: true
                                    color: batCompact.tint
                                    text: root.charging ? "󱐋" : "󰂎"
                                    opacity: batHover.hovered ? 0 : 1
                                    scale: batHover.hovered ? 0.8 : 1
                                    Behavior on opacity { NumberAnimation { duration: Motion.bar(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on scale { NumberAnimation { duration: Motion.bar(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                }
                                Label {
                                    id: batText
                                    anchors.centerIn: parent
                                    font.pixelSize: Math.round(13 * root.sBat)
                                    font.bold: true
                                    color: batCompact.tint
                                    text: root.batPct + "%"
                                    opacity: batHover.hovered ? 1 : 0
                                    scale: batHover.hovered ? 1 : 0.8
                                    Behavior on opacity { NumberAnimation { duration: Motion.bar(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on scale { NumberAnimation { duration: Motion.bar(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                }
                                HoverHandler { id: batHover }
                            }

                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: root.cAccent
                                opacity: root.island && !root.timeOnly && root.unread && root.overlay === "" ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Motion.bar(180) } }
                            }
                        }
                    }

                    // Triple-click tray: nightlight, sound, Wi-Fi, Bluetooth, notifications.
                    Row {
                        visible: root.island && !root.timeOnly && root.quick
                        Layout.alignment: Qt.AlignCenter
                        spacing: 12
                        Icon { text: "󰖔"; onClicked: Quickshell.execDetached(["sh", "-c", "pkill '^\\.?hyprsunset(-w[a-z]*)?$' || exec hyprsunset -t 5000"]) }
                        Icon {
                            text: root.sink && root.sink.audio && root.sink.audio.muted ? "󰝟" : "󰕾"
                            onClicked: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 44; implicitHeight: 6; radius: 3
                            color: Theme.alpha(root.cText, 0.25)
                            Rectangle {
                                height: parent.height; radius: 3; color: root.cText
                                width: parent.width * Math.min(1, root.sink && root.sink.audio ? root.sink.audio.volume : 0)
                            }
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6
                                function apply(mx) { if (root.sink && root.sink.audio) root.sink.audio.volume = Math.max(0, Math.min(1, (mx - 6) / parent.width)) }
                                onPressed: e => apply(e.x)
                                onPositionChanged: e => apply(e.x)
                            }
                        }
                        Icon { text: "󰂯"; onClicked: root.ipc("connectionpanel", "bluetooth") }
                        Icon { text: "󰖩"; onClicked: root.ipc("connectionpanel", "wifi") }
                        Icon { text: "󰂚"; onClicked: root.ipc("notifications", "toggle") }
                    }
                }

                // ── end ──
                GridLayout {
                    visible: !root.island
                    x: root.vert ? (parent.width - width) / 2 : parent.width - width - (BarSettings.slide ? 10 : 0)
                    y: root.vert ? parent.height - height - (BarSettings.slide ? 10 : 0) : 0
                    rowSpacing: BarSettings.slide ? 22 : 8; columnSpacing: BarSettings.slide ? 22 : 8
                    flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
                    rows: root.vert ? -1 : 1
                    columns: root.vert ? 1 : -1
                    Pill {                        // Matugen theme chip: opens the theme menu
                        bare: true
                        Btn {
                            onClicked: root.ipc("matugen", "toggle")
                            Repeater {
                                model: [Colors.wallAccent, Colors.surface2, Colors.fg]
                                Rectangle {
                                    required property color modelData
                                    implicitWidth: 9; implicitHeight: 9; radius: 4.5
                                    Layout.alignment: Qt.AlignCenter
                                    color: modelData
                                    Behavior on color { ColorAnimation { duration: Motion.bar(400) } }
                                }
                            }
                        }
                    }
                    // One capsule: status (cat, OBS, layout, battery) | tray + menu + power.
                    Pill {
                        bare: true
                        Btn {
                            visible: BarSettings.obsEnabled && root.obs !== "" && root.obsState !== "off"
                            onClicked: Quickshell.execDetached(["python3", Quickshell.shellDir + "/scripts/obs-control.py", "toggle"])
                            Label {
                                font.pixelSize: 13 * root.sObs
                                text: root.obs
                                color: (root.obsState === "recording" || root.obsState === "both")
                                       ? Theme.cDanger
                                       : (root.obsState === "streaming" ? root.cAccent : root.cText)
                            }
                        }
                        Btn {
                            visible: Weather.enabled && Weather.ready
                            onClicked: Weather.refresh()
                            // Horizontal on top/bottom bars, stacked vertical on left/right bars
                            GridLayout {
                                flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
                                rows: root.vert ? -1 : 1
                                columns: root.vert ? 1 : -1
                                rowSpacing: 0
                                columnSpacing: 5
                                Layout.alignment: Qt.AlignCenter
                                Label {
                                    Layout.alignment: Qt.AlignCenter
                                    color: root.cAccent
                                    font.pixelSize: (root.vert ? 14 : 13) * root.sWx
                                    text: Weather.icon
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                Label {
                                    Layout.alignment: Qt.AlignCenter
                                    font.pixelSize: (root.vert ? 10 : 12) * root.sWx
                                    font.bold: true
                                    text: Weather.tempText
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }
                        Btn {
                            id: layoutBtn
                            onClicked: root.toggleLayout()
                            Label {
                                font.pixelSize: 13 * root.sMenu
                                text: "󰕰"
                            }
                            // Publish this button's screen rect so LayoutPopup can anchor to it.
                            function publishAnchor() {
                                if (!layoutBtn.visible || layoutBtn.width <= 0) return
                                root.layoutAnchorRect = win.itemScreenRect(layoutBtn)
                                root.layoutAnchorGen++
                            }
                            Timer { interval: 400; running: !root.island; repeat: true; onTriggered: layoutBtn.publishAnchor() }
                            onWidthChanged: layoutPub.restart()
                            onHeightChanged: layoutPub.restart()
                            onXChanged: layoutPub.restart()
                            onYChanged: layoutPub.restart()
                            Timer { id: layoutPub; interval: 60; onTriggered: layoutBtn.publishAnchor() }
                        }
                        Btn {
                            clickable: false
                            visible: root.batShown
                            Label {
                                font.pixelSize: Math.round(13 * root.sBat)
                                color: root.batLow ? Theme.cDanger : root.cAccent
                                text: batHoverFull.hovered ? root.batPct + "%" : (root.charging ? "󱐋" : "󰂎")
                                HoverHandler { id: batHoverFull }
                            }
                        }
                        Divider {}
                        // Quick tray, revealed by the menu button.
                        GridLayout {
                            visible: root.quick
                            Layout.alignment: Qt.AlignCenter
                            Layout.leftMargin: root.vert ? 0 : 6; Layout.rightMargin: root.vert ? 0 : 6
                            Layout.topMargin: root.vert ? 6 : 0; Layout.bottomMargin: root.vert ? 6 : 0
                            flow: root.vert ? GridLayout.TopToBottom : GridLayout.LeftToRight
                            rows: root.vert ? -1 : 1
                            columns: root.vert ? 1 : -1
                            rowSpacing: 12; columnSpacing: 12
                            Icon { text: "󰖔"; onClicked: Quickshell.execDetached(["sh", "-c", "pkill '^\\.?hyprsunset(-w[a-z]*)?$' || exec hyprsunset -t 5000"]) }
                            Icon {
                                text: root.sink && root.sink.audio && root.sink.audio.muted ? "󰝟" : "󰕾"
                                onClicked: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                            }
                            Rectangle {
                                visible: !root.vert
                                implicitWidth: 56; implicitHeight: 6; radius: 3
                                color: Theme.alpha(root.cText, 0.25)
                                Rectangle {
                                    height: parent.height; radius: 3; color: root.cText
                                    width: parent.width * Math.min(1, root.sink && root.sink.audio ? root.sink.audio.volume : 0)
                                }
                                MouseArea {
                                    anchors.fill: parent; anchors.margins: -8
                                    function apply(mx) { if (root.sink && root.sink.audio) root.sink.audio.volume = Math.max(0, Math.min(1, (mx - 8) / parent.width)) }
                                    onPressed: e => apply(e.x)
                                    onPositionChanged: e => apply(e.x)
                                }
                            }
                            Icon { text: "󰂯"; onClicked: root.ipc("connectionpanel", "bluetooth") }
                            Icon { text: "󰖩"; onClicked: root.ipc("connectionpanel", "wifi") }
                            Icon { text: "󰂚"; onClicked: root.ipc("notifications", "toggle") }
                        }
                        Divider { visible: root.quick }
                        Btn { active: root.quick; onClicked: root.quick = !root.quick; Label { font.pixelSize: Math.round(13 * root.sMenu); text: "☰" } }
                        Btn { onClicked: root.ipc("powermenu", "toggle"); Label { font.pixelSize: Math.round(13 * root.sMenu); text: "⏻" } }
                    }
                }
            }
            }
        }
    }

    // ── Layout popup overlay ── one window per screen, anchored to the layout indicator.
    // It lives outside the bar window so it can extend past the bar's edge; a single instance
    // updates in place, so rapid Super+Ctrl+Space presses never stack duplicate popups.
    Variants {
        model: BarSettings.enabled ? Quickshell.screens : []
        PanelWindow {
            id: layoutOverlayWin
            required property var modelData
            screen: modelData
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:layoutpopup"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            visible: !root.island && (layoutOverlay.showing || layoutOverlay.busy)

            LayoutPopup {
                id: layoutOverlay
                vertical: root.vert
                barPos: root.pos
                anchorRect: root.layoutAnchorRect
                anchorGen: root.layoutAnchorGen
                accent: root.cAccent
                fg: root.cText
                bg: root.cPill
                scaleFactor: root.sMenu
            }

            // Each screen's overlay listens for layout announcements itself (ids inside a
            // Variants delegate cannot be reached from a sibling bar window).
            Connections {
                target: root
                function onLayoutAnnounceChanged() {
                    if (root.layoutAnnounce)
                        layoutOverlay.show(root.layoutAnnounce)
                }
            }
        }
    }
}
