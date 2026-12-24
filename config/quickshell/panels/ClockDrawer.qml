// ClockDrawer.qml - a Quickshell drawer with calendar + reminders, music + lyrics, clock + timer,
// screen time, profile dashboard and a Hyprland workspace overview.
//
// Needs:   quickshell, playerctl, cava, wpctl (PipeWire), brightnessctl, nmcli, bluetoothctl,
//          rfkill, powerprofilesctl, hyprsunset, notify-send, paplay, python3
// Helpers: scripts/sysinfo.py, scripts/devices.py, scripts/lyrics.py, scripts/screen-time.py, cava.conf
// Singletons expected from your shell: Colors, Appearance, ShellState
// IPC:     qs ipc call clockdrawer toggle | open | close | page <0-5> | toggleTimer
// Keys:    Esc close  -  Left/Right/Tab switch page  -  1-6 jump to a page  -  Space play/pause or start/pause timer
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Shapes
import "../core"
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

    // ── Hand-off with the other panels (PanelSwitcher + MorphReveal) ──
    // Opening this panel while another is open morphs that one into this one.
    onOpenedChanged: opened ? PanelSwitcher.open("clockdrawer") : PanelSwitcher.close("clockdrawer")
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "clockdrawer" && root.opened) root.close() }
    }
    // The window is fullscreen with an input mask, so clicks outside the drawer
    // reach other apps; the focus grab still closes it on an outside click.
    HyprlandFocusGrab { windows: [panel]; active: root.opened; onCleared: root.close() }

    property bool opened: false
    property bool windowVisible: false
    property int page: 0
    // Section order. This one list drives the header navigation selectors, the section
    // titles and the Japanese labels; it matches the page indices 0..6, keyboard 1..7 and
    // `qs ipc call clockdrawer page N`:
    //   0 Calendar · 1 Player · 2 Clock · 3 Screen Time · 4 Profile · 5 Weather · 6 Workspaces
    readonly property var sections: [
        { id: "calendar",   icon: "󰃭", title: "CALENDAR",    jp: "カレンダー" },
        { id: "player",     icon: "󰝚", title: "PLAYER",      jp: "プレイヤー" },
        { id: "clock",      icon: "󰥔", title: "CLOCK",       jp: "時計" },
        { id: "screentime", icon: "󰔛", title: "SCREEN TIME", jp: "スクリーンタイム" },
        { id: "profile",    icon: "󰀄", title: "PROFILE",     jp: "プロフィール" },
        { id: "weather",    icon: "󰖐", title: "WEATHER",     jp: "天気" },
        { id: "workspaces", icon: "󰕰", title: "WORKSPACES",  jp: "ワークスペース" }
    ]

    // ---- settings ---------------------------------------------------------------------
    property string lockCommand: "qs ipc call lock lock || loginctl lock-session"
    readonly property string barPosition: BarSettings.activePosition === "bottom" ? "bottom" : "top"
    readonly property bool barAtBottom: barPosition === "bottom"
    readonly property int barEdgeOffset: BarSettings.slide ? 0 : 72   // Pop docks the drawer to the edge
    readonly property bool clock24h: Preferences.clock24h
    property bool showSeconds: true        // persisted
    property bool shuffleOn: false
    property string loopMode: "None"
    property var clockStyleNames: ["Minimal", "Numbers", "Roman", "Kanji"]
    readonly property bool jp: clockStyle === 3   // kanji dot on: dates, clock and titles switch to Japanese
    property real planeOx: 0
    property real planeOy: 0
    property real planeNoseAngle: -45             // direction the airplane glyph points (0 = right, -90 = up)
    property var jpDays: ["日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"]

    // ---- easter eggs / quick effects -------------------------------------------------------
    property string eggText: ""
    property real eggT: 0
    property real confettiT: 0
    property bool confettiRainbow: false
    property real rainT: 0
    property real planeT: 0
    property real timeWarp: 0
    property int capTaps: 0
    property string typed: ""
    property bool volEgg: false
    property int relTaps: 0
    property int titleTaps: 0
    property int bannerTaps: 0
    property real bannerT: 0
    property real sparkX: 0
    property real sparkY: 0
    property real sparkT: 0
    readonly property string timeEgg: {
        const h = now.getHours(), m = now.getMinutes()
        if (h % 12 === 11 && m === 11) return "make a wish ✦"
        if (h === 13 && m === 37) return "1337"
        if (h % 12 === 3 && m === 14) return "π"
        return ""
    }
    onTimeEggChanged: {
        if (timeEgg.length && opened) {
            eggFlash(timeEgg)
            if (timeEgg.indexOf("wish") >= 0) confetti(false)
        }
    }

    property date now: new Date()
    property date shownMonth: new Date(new Date().getFullYear(), new Date().getMonth(), 1)
    property date selectedDate: new Date()

    property string trackTitle: "Nothing playing"
    property string trackArtist: "Open your music player"
    property string artUrl: ""
    property string playbackStatus: "Stopped"

    // cava: raw targets come from the process, smoothed values are what gets drawn.
    property var cavaTarget: []
    property var cavaSmooth: []

    // Playback position is advanced locally every frame and re-synced from playerctl.
    property real trackPosition: 0
    property real trackDuration: 0
    property bool seekInProgress: false
    property double lastSeekAt: 0

    property string screenTimeToday: "Starting tracker…"
    property var screenTimeHours: Array(24).fill(0)
    property var screenTimeHalfHours: Array(48).fill(0)
    property int screenTimeTotalSeconds: 0
    property int screenTimeAverageSeconds: 0
    property var screenTimeApps: []
    property var screenTimePeriodRows: ({ hourly: [], daily: [], weekly: [], monthly: [], yearly: [] })
    property string screenTimePeriod: "daily"
    property var screenTimePeriods: ["hourly", "daily", "weekly", "monthly", "yearly"]

    // Profile (persisted to clockdrawer-profile.json)
    property string profileName: ""
    property string profileHandle: ""
    property string profileBio: ""
    property string profileAvatar: ""
    property bool profileEditing: false
    property int tasksDone: 1
    property int tasksTotal: 3

    // System stats (fed by sysinfo.py while the Profile tab is open)
    property real sysCpu: 0
    property var cpuHist: []
    property var memHist: []
    property var tempHist: []
    property var diskHist: []
    property real pageSweep: 1                     // line that draws across the top on a page change
    property real sysMemUsed: 0
    property real sysMemTotal: 1
    property real sysDiskUsed: 0
    property real sysDiskTotal: 1
    property real sysUptime: 0
    property real sysLoad: 0
    property real sysTemp: -1
    property int sysBattery: -1
    property bool sysCharging: false
    property string sysHost: ""
    property string sysKernel: ""
    property real sysGpu: -1
    property string sysGpuName: ""
    property real sysNetRx: -1
    property real sysNetTx: -1
    property string sysNetIface: ""
    property real sysSwapUsed: 0
    property real sysSwapTotal: 0

    // The player UI exists on both the Music and Profile tabs.
    readonly property bool playerVisible: opened && (page === 1 || page === 4)

    // Quick controls (Profile tab)
    property real volume: 0
    property bool muted: false
    property real brightness: 0
    property bool brightnessAvailable: true
    property bool eyeProtection: false
    property int eyeLevel: 1
    property var eyeNames: ["Soft", "Warm", "Night"]
    property var eyeTemps: [5000, 4000, 3000]

    // Connected Bluetooth / wired devices (fed by devices.py)
    property var connectedDevices: []

    // ---- Lyrics (lyrics.py -> LRCLIB) -------------------------------------------------
    property var lyricsLines: []
    property string lyricsStatus: "idle"
    property string lyricsPlain: ""
    property string lyricsFor: ""
    property string lyricsKey: ""

    // Index of the line being sung, found with a binary search so it is cheap every frame.
    readonly property int lyricIndex: {
        const lines = lyricsLines
        if (lyricsStatus !== "synced" || !lines.length) return -1
        const p = trackPosition + 0.12
        let lo = 0
        let hi = lines.length - 1
        let found = -1
        while (lo <= hi) {
            const mid = (lo + hi) >> 1
            if (lines[mid].t <= p) { found = mid; lo = mid + 1 }
            else hi = mid - 1
        }
        return found
    }
    readonly property string currentLyric: {
        if (lyricsStatus === "synced") return lyricIndex >= 0 ? lyricsLines[lyricIndex].text : "♪"
        if (lyricsStatus === "loading") return "Finding lyrics…"
        if (lyricsStatus === "instrumental") return "Instrumental ♪"
        if (lyricsStatus === "plain") return "Lyrics aren't time-synced"
        if (lyricsStatus === "none" || lyricsStatus === "error") return "No lyrics found"
        return ""
    }
    readonly property string nextLyric: {
        if (lyricsStatus !== "synced") return ""
        const n = lyricIndex + 1
        return n < lyricsLines.length ? lyricsLines[n].text : ""
    }

    // ---- Timer (keeps running while the drawer is closed) -----------------------------
    property string clockMode: "clock"
    property int timerTotal: 300
    property real timerRemaining: 300
    property real timerEndsAt: 0
    property bool timerRunning: false
    property bool timerFinished: false

    // ---- Hyprland workspace overview (Stage-style + Lua hl.dsp.*) -------------------
    property var workspaceList: []
    property var windowList: []
    property int activeWorkspaceId: -1
    property int pendingWs: -1
    property string dragAddr: ""
    property string dragGlyph: ""
    property string dragTitle: ""
    property int dragFromWs: -1
    property int dropWs: -1
    property real wsWave: 1                       // workspace cards ripple-in (0..1)
    property string wsToast: ""
    property real wsToastT: 1
    property string wsHoverTitle: ""
    property string pendingWin: ""
    property string grabAddr: ""              // window picked up with a double-tap
    property string grabTitle: ""
    property int grabFromWs: -1
    property string wsRawWs: ""
    property string wsRawWin: ""
    property real dragX: 0
    property real dragY: 0
    property var dragToplevel: null
    // wallpaper behind each stage cell (same path WallpaperPicker uses)
    readonly property string homeDir: Quickshell.env("HOME") || ""
    property string wallSource: "file://" + homeDir + "/.cache/wallpaper-current"
    readonly property var hyprToplevels: Hyprland.toplevels ? Hyprland.toplevels.values : []
    // Always show workspaces 1-10 (empty ones too, so you can jump to or drop onto them), plus any higher ones in use.
    readonly property var wsSlots: {
        const ids = {}
        for (let i = 1; i <= 10; i++) ids[i] = true
        for (const w of workspaceList) ids[Number(w.id)] = true
        if (activeWorkspaceId > 0) ids[activeWorkspaceId] = true
        return Object.keys(ids).map(Number).sort((a, b) => a - b).map(i => ({ id: i }))
    }
    readonly property int wsBusyCount: workspaceList.filter(w => Number(w.windows) > 0).length

    function windowsForWorkspace(id) {
        return root.windowList.filter(w => w.workspace && Number(w.workspace.id) === Number(id))
    }

    function toplevelsForWorkspace(id) {
        const list = root.hyprToplevels || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const t = list[i]
            const c = t && t.lastIpcObject ? t.lastIpcObject : null
            if (!c || !c.workspace) continue
            if (Number(c.workspace.id) === Number(id)) out.push(t)
        }
        // most recent focus first — Stage stack order
        out.sort(function(a, b) {
            const ca = a.lastIpcObject, cb = b.lastIpcObject
            return (ca ? ca.focusHistoryID : 999) - (cb ? cb.focusHistoryID : 999)
        })
        return out
    }

    function normalizeAddr(addr) {
        let a = String(addr || "")
        if (a.startsWith("address:")) a = a.slice(8)
        if (!a.startsWith("0x")) a = "0x" + a
        return a
    }

    function winSelector(addr) {
        return '"address:' + normalizeAddr(addr) + '"'
    }

    function toplevelByAddress(addr) {
        if (!addr) return null
        const a = normalizeAddr(addr)
        const list = root.hyprToplevels || []
        for (let i = 0; i < list.length; i++) {
            const c = list[i] && list[i].lastIpcObject
            if (c && normalizeAddr(c.address) === a) return list[i]
        }
        return null
    }

    function layoutPreview(wins, viewW, viewH) {
        if (!wins || !wins.length || viewW < 8 || viewH < 8) return []
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
        const parsed = []
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i]
            const at = w.at || [0, 0]
            const size = w.size || [100, 100]
            const x = Number(at[0]) || 0
            const y = Number(at[1]) || 0
            const ww = Math.max(40, Number(size[0]) || 100)
            const hh = Math.max(40, Number(size[1]) || 100)
            parsed.push({ x: x, y: y, w: ww, h: hh, win: w, index: i })
            if (x < minX) minX = x
            if (y < minY) minY = y
            if (x + ww > maxX) maxX = x + ww
            if (y + hh > maxY) maxY = y + hh
        }
        const spanX = Math.max(1, maxX - minX)
        const spanY = Math.max(1, maxY - minY)
        const pad = 8
        const scale = Math.min((viewW - pad * 2) / spanX, (viewH - pad * 2) / spanY)
        const ox = (viewW - spanX * scale) / 2
        const oy = (viewH - spanY * scale) / 2
        return parsed.map(function(p) {
            return {
                x: ox + (p.x - minX) * scale,
                y: oy + (p.y - minY) * scale,
                w: Math.max(14, p.w * scale),
                h: Math.max(14, p.h * scale),
                win: p.win,
                index: p.index
            }
        })
    }

    function workspaceAppIcon(app) {
        const name = String(app || "").toLowerCase()
        if (name.includes("zen")) return "󰀹"
        if (name.includes("firefox")) return "󰈹"
        if (name.includes("chrom") || name.includes("brave")) return ""
        if (name.includes("focus")) return "󰥔"
        if (name.includes("kitty") || name.includes("terminal") || name.includes("foot") || name.includes("alacritty") || name.includes("wezterm")) return ""
        if (name.includes("code") || name.includes("codium") || name.includes("nvim") || name.includes("neovim") || name.includes("vim")) return "󰨞"
        if (name.includes("nautilus") || name.includes("dolphin") || name.includes("thunar") || name.includes("nemo")) return ""
        if (name.includes("spotify")) return ""
        if (name.includes("discord")) return ""
        return "󰣆"
    }

    // Jump straight to one window (closes the drawer first, like goToWorkspace).
    function focusWindow(addr) {
        if (!addr) return
        root.pendingWin = root.normalizeAddr(addr)
        root.close()
        workspaceDefer.restart()
    }

    function goToWorkspace(id) {
        const ws = Number(id)
        if (!(ws >= 1)) return
        root.pendingWs = ws
        root.close()
        workspaceDefer.restart()
    }

    Timer {
        id: workspaceDefer
        interval: 16
        repeat: false
        onTriggered: {
            const ws = root.pendingWs
            const win = root.pendingWin
            root.pendingWs = -1
            root.pendingWin = ""
            if (win !== "") {
                Quickshell.execDetached(WS.dispatchCommand("hl.dsp.focus({ window = \"address:" + win + "\" })", "focuswindow", "address:" + win))
                return
            }
            if (!(ws >= 1)) return
            Quickshell.execDetached(WS.focusCommand(ws))
        }
    }

    // pocket-dots / Hyprland Lua: hl.dsp.window.move (NOT hl.dsp.move)
    function moveWindowToWorkspace(addr, ws) {
        if (!addr || !(Number(ws) >= 1)) return
        const target = Number(ws)
        const sel = root.winSelector(addr)
        Quickshell.execDetached(WS.dispatchCommand(
            "hl.dsp.window.move({ workspace = " + target + ", follow = false, window = " + sel + " })",
            "movetoworkspacesilent", target + "," + sel.replace(/"/g, "")))
        try { Hyprland.refreshToplevels() } catch (e) {}
        root.refreshWorkspaces()
    }

    // Drops the window picked up with a double-tap onto workspace `ws`.
    function moveGrabbed(ws) {
        if (root.grabAddr === "" || !(Number(ws) >= 1)) return
        const addr = root.grabAddr
        const title = root.grabTitle
        const from = root.grabFromWs
        root.grabAddr = ""
        if (Number(ws) === from) return
        root.moveWindowToWorkspace(addr, Number(ws))
        root.wsToast = (title || "Window") + "  →  workspace " + ws
        wsToastAnim.restart()
    }

    function clearIconDrag() {
        root.dragAddr = ""
        root.dragGlyph = ""
        root.dragTitle = ""
        root.dragFromWs = -1
        root.dropWs = -1
        root.dragToplevel = null
    }

    function seedWorkspaces() {
        const f = Hyprland.focusedWorkspace
        if (f) activeWorkspaceId = f.id
        workspaceList = Hyprland.workspaces.values.filter(w => w.id > 0)
            .map(w => ({ id: w.id, windows: w.toplevels ? w.toplevels.values.length : 0 }))
        windowList = hyprToplevels.map(t => t ? t.lastIpcObject : null)
            .filter(c => c && c.workspace && Number(c.workspace.id) > 0)
        // let the next hyprctl poll overwrite the seed even if its text is unchanged
        wsRawWs = ""
        wsRawWin = ""
        try { Hyprland.refreshToplevels() } catch (e) {}
        refreshWorkspaces()
    }

    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() {
            if (Hyprland.focusedWorkspace) root.activeWorkspaceId = Hyprland.focusedWorkspace.id
        }
    }

    function refreshWorkspaces() {
        if (!workspaceQuery.running) workspaceQuery.running = true
        if (!windowQuery.running) windowQuery.running = true
        if (!activeWorkspaceQuery.running) activeWorkspaceQuery.running = true
    }

    // ---- Quick settings (Profile tab) --------------------------------------------------
    property bool quickWifi: false
    property bool quickBluetooth: false
    property bool quickAirplane: false
    property bool quickMicOn: true
    property bool quickPowerSaver: false
    property string quickHint: ""

    // ---- Screen time clearing -----------------------------------------------------------
    property bool confirmClear: false
    property bool clearPending: false

    // ---- Profile banner -----------------------------------------------------------------
    readonly property string defaultAscii: "█   █  █████  █   █  █████\n█   █  █   █  ██ ██  █    \n█████  █   █  █ █ █  ████ \n█   █  █   █  █   █  █    \n█   █  █████  █   █  █████"
    property string profileAscii: defaultAscii

    // ---- animation driver properties ------------------------------------------------
    property real reveal: opened ? 1 : 0          // popup open / close progress
    property real headerReveal: 1                 // page title fade
    property real trackReveal: 1                  // track change fade/slide
    property real rowsReveal: 1                   // screen-time rows grow-in
    property real calOpacity: 1                   // month swap
    property real calShift: 0
    property int pendingDelta: 0

    // ---- Calendar reminders -------------------------------------------------------------
    property int calTab: 0                        // 0 = tasks, 1 = reminders
    property real calWave: 1                      // month grid ripple-in (0..1)
    property var reminders: []                    // [{ rid, text, when (ms), fired }]
    property int remSeq: 0
    // The time being picked; starts at the next full hour.
    property int remHour: { const h = (new Date().getHours() + 1) % 24; return h % 12 === 0 ? 12 : h % 12 }
    property int remMin: 0
    property bool remPM: (new Date().getHours() + 1) % 24 >= 12
    readonly property bool remValid: remWhenFor(selectedDate) > now.getTime()

    property real clockSeconds: 0
    property real clockMinutes: 0
    property real clockHours: 0

    Behavior on reveal {
        NumberAnimation {
            duration: Motion.panel(root.opened ? 460 : 240)
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened ? Motion.decel : Motion.accel
        }
    }

    // ---- reusable bits ---------------------------------------------------------------
    component IconButton: Item {
        id: btn
        property string glyph: ""
        property string altGlyph: ""
        property bool showAlt: false
        property color tint: Colors.fg
        property int size: 29
        property bool clickable: true
        signal clicked()

        width: glyphA.implicitWidth
        height: glyphA.implicitHeight
        scale: area.pressed ? 0.8 : (area.containsMouse ? 1.12 : 1)
        Behavior on scale { NumberAnimation { duration: Motion.panel(170); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        Text {
            id: glyphA
            anchors.centerIn: parent
            text: btn.glyph
            color: btn.tint
            font.pixelSize: btn.size
            opacity: btn.showAlt ? 0 : 1
            scale: btn.showAlt ? 0.55 : 1
            rotation: btn.showAlt ? -70 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on scale { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on rotation { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        Text {
            anchors.centerIn: parent
            text: btn.altGlyph
            color: btn.tint
            font.pixelSize: btn.size
            opacity: btn.showAlt ? 1 : 0
            scale: btn.showAlt ? 1 : 0.55
            rotation: btn.showAlt ? 0 : 70
            Behavior on opacity { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on scale { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on rotation { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        MouseArea {
            id: area
            enabled: btn.clickable
            anchors.fill: parent
            anchors.margins: -12
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    // A page slides + fades in/out depending on which side the current page is on.
    component Page: Item {
        id: pg
        property int index: 0
        property int currentPage: 0
        readonly property bool active: currentPage === index

        anchors.fill: parent
        opacity: active ? 1 : 0
        visible: opacity > 0.01
        enabled: active
        scale: active ? 1 : 0.975
        transformOrigin: Item.Center
        Behavior on scale { NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        // lateral slide on a spring: it overshoots a touch and settles
        transform: Translate {
            x: pg.active ? 0 : (pg.currentPage > pg.index ? -120 : 120)
            Behavior on x { NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        Behavior on opacity { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
    }

    // ---- helpers ---------------------------------------------------------------------
    component ProfileField: TextField {
        id: pf
        property bool editing: false
        property color textTint: Colors.fg

        readOnly: !editing
        activeFocusOnPress: editing
        selectByMouse: editing
        color: textTint
        placeholderTextColor: Colors.label2
        font.family: Appearance.font
        verticalAlignment: TextInput.AlignVCenter
        leftPadding: editing ? 16 : 0
        rightPadding: editing ? 16 : 0
        Behavior on leftPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on rightPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        background: G2Rect {
            radius: Math.min(Theme.r(20), pf.height / 2)
            color: pf.editing ? Colors.fill2 : "transparent"
            border.width: Preferences.bw(pf.editing && pf.activeFocus ? 1 : 0)
            border.color: Colors.wallAccent
            Behavior on color { ColorAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on border.width { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
    }

    component ProfileBio: TextArea {
        id: pb
        property bool editing: false

        readOnly: !editing
        activeFocusOnPress: editing
        selectByMouse: editing
        wrapMode: TextEdit.Wrap
        color: Colors.label2
        placeholderTextColor: Colors.label2
        font.family: Appearance.font
        font.pixelSize: 13
        leftPadding: editing ? 16 : 0
        rightPadding: editing ? 16 : 0
        topPadding: editing ? 12 : 0
        bottomPadding: editing ? 12 : 0
        Behavior on leftPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on rightPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on topPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on bottomPadding { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        background: G2Rect {
            radius: Theme.r(16)
            color: pb.editing ? Colors.fill2 : "transparent"
            border.width: Preferences.bw(pb.editing && pb.activeFocus ? 1 : 0)
            border.color: Colors.wallAccent
            Behavior on color { ColorAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on border.width { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
    }

    // Ring gauge with an icon in the middle; hovering swaps the icon for the numbers.
    component RingCard: G2Rect {
        id: rc
        property real value: 0          // 0..1
        property string glyph: ""
        property string label: ""
        property string detail: ""
        property string valueText: ""
        property real shown: 0
        property real entrance: 1
        property var history: []        // samples 0..1 for the sparkline
        property real sparkDrawn: 0
        readonly property bool hovered: hov.hovered
        signal clicked()

        radius: Theme.r(22)
        color: hovered ? Qt.lighter(Colors.fill2, 1.18) : Colors.fill2
        scale: (hovered ? 1.045 : 1) * (0.82 + 0.18 * entrance)
        opacity: entrance
        transformOrigin: Item.Center
        Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on opacity { NumberAnimation { duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        onValueChanged: shown = Math.max(0, Math.min(1, value))
        Component.onCompleted: shown = Math.max(0, Math.min(1, value))
        onShownChanged: ring.requestPaint()
        Behavior on shown { NumberAnimation { duration: Motion.panel(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        HoverHandler { id: hov }

        // soft outer glow on hover
        G2Rect {
            anchors.centerIn: parent
            width: parent.width + 10
            height: parent.height + 10
            radius: Theme.r(22)
            color: "transparent"
            border.width: Preferences.bw(2)
            border.color: Colors.wallAccent
            opacity: rc.hovered ? 0.35 : 0
            scale: rc.hovered ? 1.02 : 0.92
            Behavior on opacity { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on scale { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        Canvas {
            property string themeKey: [Colors.wallAccent, Colors.label2, Colors.fg, Theme.shapeScale].join()
            onThemeKeyChanged: requestPaint()
            id: ring
            width: Math.min(96, rc.height - 18)
            height: width
            anchors.centerIn: parent
            antialiasing: true
            scale: rc.hovered ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                const cx = width / 2
                const cy = height / 2
                const r = width / 2 - 6
                ctx.lineWidth = 6
                ctx.lineCap = Theme.shapeScale < 0.25 ? "butt" : "round"

                ctx.globalAlpha = 0.25
                ctx.strokeStyle = Colors.label2
                ctx.beginPath()
                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                ctx.stroke()

                if (rc.shown > 0.005) {
                    ctx.globalAlpha = 1
                    ctx.strokeStyle = Colors.wallAccent
                    ctx.beginPath()
                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * rc.shown)
                    ctx.stroke()
                }
                ctx.globalAlpha = 1
            }
            Component.onCompleted: requestPaint()
        }

        Text {
            anchors.centerIn: ring
            text: rc.glyph
            color: Colors.fg
            font.pixelSize: 28
            opacity: rc.hovered ? 0 : 1
            scale: rc.hovered ? 0.55 : 1
            rotation: rc.hovered ? -18 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on scale { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on rotation { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        Column {
            anchors.centerIn: ring
            spacing: 1
            opacity: rc.hovered ? 1 : 0
            scale: rc.hovered ? 1 : 0.75
            Behavior on opacity { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on scale { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rc.label
                color: Colors.wallAccent
                font.family: Appearance.font
                font.pixelSize: 10
                font.letterSpacing: 1.4
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rc.valueText.length ? rc.valueText : Math.round(rc.shown * 100) + "%"
                color: Colors.fg
                font.family: Appearance.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 74
                horizontalAlignment: Text.AlignHCenter
                text: rc.detail
                color: Colors.label2
                font.family: Appearance.font
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: rc.clicked()
        }
    }

    // Round quick-setting button. Left-click toggles (hasDouble delays it slightly so a double-click can
    // be told apart), right-click and double-click have their own signals. Ripples, a wiggling icon and
    // a breathing ring while it is on keep it lively.
    component QuickTile: G2Rect {
        id: tile
        property string glyph: ""
        property bool active: false
        property bool hasDouble: false
        property bool launched: false
        property real pop: 1
        readonly property bool hovered: tileArea.containsMouse
        signal clicked()
        signal doubleClicked()
        signal rightClicked()

        width: 44
        height: 44
        radius: tileArea.pressed ? M3.cornerS : (active ? M3.cornerM : Theme.circle(width))
        color: active ? M3.primary : M3.surfaceContainerHigh
        scale: pop
        Behavior on radius { NumberAnimation { duration: Motion.panel(250); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on scale { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        onActiveChanged: wiggle.restart()
        onLaunchedChanged: if (!launched) wiggle.restart()

        function burst(big) {
            rippleAnim.big = big
            rippleAnim.restart()
        }

        StateLayer {
            radius: tile.radius
            tint: tile.active ? M3.primaryText : M3.surfaceText
            hovered: tile.hovered
            pressed: tileArea.pressed
        }

        // click ripple
        G2Rect {
            id: ripple
            anchors.centerIn: parent
            width: tile.width
            height: width
            radius: Theme.circle(width)
            color: tile.active ? Colors.bg : Colors.wallAccent
            opacity: 0
            scale: 0.2
        }

        ParallelAnimation {
            id: rippleAnim
            property bool big: false
            NumberAnimation { target: ripple; property: "scale"; from: 0.2; to: rippleAnim.big ? 1.9 : 1.0; duration: Motion.panel(rippleAnim.big ? 650 : 420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            SequentialAnimation {
                NumberAnimation { target: ripple; property: "opacity"; to: rippleAnim.big ? 0.5 : 0.4; duration: Motion.panel(80) }
                NumberAnimation { target: ripple; property: "opacity"; to: 0; duration: Motion.panel(rippleAnim.big ? 570 : 340) }
            }
        }

        // little pop for a double-click
        SequentialAnimation {
            id: popAnim
            NumberAnimation { target: tile; property: "pop"; to: 1.22; duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: tile; property: "pop"; to: 1; duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }

        Text {
            id: tileIcon
            anchors.centerIn: parent
            opacity: tile.launched ? 0.1 : 1
            Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            text: tile.glyph
            color: tile.active ? Colors.bg : Colors.fg
            font.pixelSize: 19
            Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        SequentialAnimation {
            id: wiggle
            ParallelAnimation {
                NumberAnimation { target: tileIcon; property: "scale"; to: 1.35; duration: Motion.panel(110); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                NumberAnimation { target: tileIcon; property: "rotation"; to: -14; duration: Motion.panel(110); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            }
            NumberAnimation { target: tileIcon; property: "rotation"; to: 12; duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            ParallelAnimation {
                NumberAnimation { target: tileIcon; property: "scale"; to: 1; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                NumberAnimation { target: tileIcon; property: "rotation"; to: 0; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            }
        }

        Timer {
            id: singleTimer
            interval: 230
            onTriggered: tile.clicked()
        }

        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: mouse => {
                tile.burst(false)
                if (mouse.button === Qt.RightButton) {
                    tile.rightClicked()
                } else if (tile.hasDouble) {
                    singleTimer.restart()
                } else {
                    tile.clicked()
                }
            }
            onDoubleClicked: mouse => {
                if (mouse.button !== Qt.LeftButton) return
                if (tile.hasDouble) {
                    singleTimer.stop()
                    tile.burst(true)
                    popAnim.restart()
                    tile.doubleClicked()
                } else {
                    // tiles without a double-click action treat a quick second tap as another click
                    tile.burst(false)
                    tile.clicked()
                }
            }
        }
    }

    // A wavy underline that draws itself left to right. Call play() to run it.
    component Squiggle: Canvas {
        property string themeKey: [Colors.wallAccent, Colors.label2, Colors.fg, Theme.shapeScale].join()
        onThemeKeyChanged: requestPaint()
        id: sq
        property real progress: 0
        property real amp: 2.2
        property real wavelength: 13
        property color tint: Colors.wallAccent
        function play() { sqAnim.restart() }
        NumberAnimation { id: sqAnim; target: sq; property: "progress"; from: 0; to: 1; duration: Motion.panel(700); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        onProgressChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (progress <= 0.001 || width < 4) return
            ctx.lineWidth = 2
            ctx.lineCap = Theme.shapeScale < 0.25 ? "butt" : "round"
            ctx.strokeStyle = tint
            ctx.beginPath()
            const end = width * progress
            for (let x = 0; x <= end; x += 1.5) {
                const y = height / 2 + Math.sin(x / wavelength * Math.PI * 2) * amp
                if (x === 0) ctx.moveTo(x, y)
                else ctx.lineTo(x, y)
            }
            ctx.stroke()
        }
    }

    // A little burst of sparks. Call fire() to play it.
    component Sparkle: Item {
        id: sp
        property real t: 0
        property color tint: Colors.wallAccent
        width: 1
        height: 1
        z: 50

        function fire() { burst.restart() }

        NumberAnimation { id: burst; target: sp; property: "t"; from: 0; to: 1; duration: Motion.panel(620); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

        Repeater {
            model: 8
            delegate: G2Rect {
                required property int index
                width: 4
                height: 4
                radius: Theme.r(2)
                color: sp.tint
                x: Math.cos(index * Math.PI / 4) * 22 * sp.t - width / 2
                y: Math.sin(index * Math.PI / 4) * 22 * sp.t - height / 2
                opacity: sp.t > 0 && sp.t < 1 ? 1 - sp.t : 0
                scale: 1 - sp.t * 0.5
            }
        }
    }

    // One character of a rolling readout: the old glyph slides up and out while the new one rises in.
    component RollChar: Item {
        id: rch
        property string char: ""
        property color tint: Colors.fg
        property string family: ""
        property int size: 38
        property string current: char
        property string previous: ""

        // reserve the width of a digit so the readout never jitters sideways
        width: digitProbe.implicitWidth
        height: digitProbe.implicitHeight
        clip: true

        onCharChanged: {
            previous = current
            current = char
            rollAnim.restart()
        }

        Text {
            id: digitProbe
            visible: false
            text: /[0-9]/.test(rch.char) ? "0" : rch.char
            font.family: rch.family
            font.pixelSize: rch.size
        }
        Text {
            id: rollOld
            anchors.horizontalCenter: parent.horizontalCenter
            text: rch.previous
            color: rch.tint
            font.family: rch.family
            font.pixelSize: rch.size
            opacity: 0
        }
        Text {
            id: rollNew
            anchors.horizontalCenter: parent.horizontalCenter
            text: rch.current
            color: rch.tint
            font.family: rch.family
            font.pixelSize: rch.size
            Behavior on color { ColorAnimation { duration: Motion.panel(250); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        ParallelAnimation {
            id: rollAnim
            NumberAnimation { target: rollNew; property: "y"; from: rch.height * 0.55; to: 0; duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: rollNew; property: "opacity"; from: 0; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: rollOld; property: "y"; from: 0; to: -rch.height * 0.55; duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
            NumberAnimation { target: rollOld; property: "opacity"; from: 1; to: 0; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }
    }

    component RollText: Row {
        id: rtx
        property string text: ""
        property color tint: Colors.fg
        property string family: ""
        property int size: 38

        Repeater {
            model: rtx.text.length
            delegate: RollChar {
                required property int index
                char: rtx.text.charAt(index)
                tint: rtx.tint
                family: rtx.family
                size: rtx.size
            }
        }
    }

    // Small round action button (edit, lock, power).
    component RoundAction: G2Rect {
        id: ra
        property string glyph: ""
        signal clicked()

        width: 36
        height: 36
        radius: raArea.pressed ? M3.cornerS : Theme.circle(36)
        color: M3.surfaceContainerHigh
        Behavior on radius { NumberAnimation { duration: Motion.panel(250); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }

        StateLayer {
            radius: ra.radius
            hovered: raArea.containsMouse
            pressed: raArea.pressed
        }
        Text {
            anchors.centerIn: parent
            text: ra.glyph
            color: M3.surfaceText
            font.pixelSize: 17
        }
        MouseArea {
            id: raArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ra.clicked()
        }
    }

    // Seek bar: grows on hover, reports drags through signals so the owner decides what to do.
    component SeekBar: Item {
        id: sk
        property real position: 0
        property real duration: 0
        readonly property real progress: duration > 0 ? Math.max(0, Math.min(1, position / duration)) : 0
        readonly property bool active: skMouse.containsMouse || skMouse.pressed
        signal seekStart()
        signal seekTo(real position)
        signal seekEnd(bool commit)

        height: 16

        G2Rect {
            x: Math.min(parent.width, parent.width * sk.progress + 6)
            width: Math.max(0, parent.width - x)
            anchors.verticalCenter: parent.verticalCenter
            height: 10
            radius: height / 2
            color: M3.primaryContainer
        }
        G2Rect {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width * sk.progress - 6)
            height: 10
            radius: height / 2
            color: M3.primary
        }
        G2Rect {
            width: skMouse.pressed ? 2 : 4
            height: 18
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * sk.progress - width / 2))
            color: M3.primary
            Behavior on width { NumberAnimation { duration: Motion.panel(100) } }
        }

        MouseArea {
            id: skMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: sk.duration > 0
            cursorShape: Qt.PointingHandCursor

            function at(x) {
                return Math.max(0, Math.min(1, x / width)) * sk.duration
            }

            onPressed: mouse => {
                sk.seekStart()
                sk.seekTo(at(mouse.x))
            }
            onPositionChanged: mouse => { if (pressed) sk.seekTo(at(mouse.x)) }
            onReleased: sk.seekEnd(true)
            onCanceled: sk.seekEnd(false)
        }
    }

    // Fluid synced lyrics: the active line glides to a fixed spot while its neighbours fade and
    // shrink away from it. Click a line to jump there. Unsynced lyrics fall back to plain scrolling.
    component LyricsView: Item {
        id: lv
        property var lines: []
        property int index: -1
        property string status: "idle"
        property string plain: ""
        property int pixelSize: 24
        property color fadeColor: Colors.bg
        readonly property bool synced: status === "synced" && lines.length > 0
        signal lineClicked(real t)

        onIndexChanged: follow()
        onLinesChanged: {
            followAnim.stop()
            list.contentY = -list.topMargin
            Qt.callLater(follow)
        }
        onSyncedChanged: Qt.callLater(follow)

        function follow() {
            if (!synced) return
            const i = Math.max(0, index)
            const item = list.itemAtIndex(i)
            if (!item) {
                list.positionViewAtIndex(i, ListView.Center)
                return
            }
            followAnim.stop()
            followAnim.to = item.y + item.height / 2 - list.height * 0.4
            followAnim.restart()
        }

        NumberAnimation {
            id: followAnim
            target: list
            property: "contentY"
            duration: Motion.panel(760)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
        }

        ListView {
            id: list
            anchors.fill: parent
            visible: lv.synced
            clip: true
            interactive: false
            spacing: 6
            cacheBuffer: 6000
            topMargin: height * 0.4
            bottomMargin: height * 0.6
            model: lv.synced ? lv.lines : []

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool current: index === lv.index
                readonly property int dist: Math.abs(index - lv.index)

                width: list.width
                height: lineText.implicitHeight + 14

                Text {
                    id: lineText
                    x: 4
                    y: 7
                    width: parent.width - 12
                    text: row.modelData.text
                    wrapMode: Text.WordWrap
                    font.family: Appearance.font
                    font.pixelSize: lv.pixelSize
                    color: row.current ? Colors.fg : Colors.label2
                    opacity: row.current ? 1 : Math.max(0.14, 0.55 - row.dist * 0.11)
                    scale: row.current ? 1 : 0.86
                    transformOrigin: Item.Left
                    Behavior on opacity { NumberAnimation { duration: Motion.panel(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on scale { NumberAnimation { duration: Motion.panel(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on color { ColorAnimation { duration: Motion.panel(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lv.lineClicked(row.modelData.t)
                }
            }
        }

        Flickable {
            anchors.fill: parent
            visible: lv.status === "plain"
            clip: true
            contentWidth: width
            contentHeight: plainText.implicitHeight + 40
            boundsBehavior: Flickable.StopAtBounds

            Text {
                id: plainText
                x: 4
                y: 20
                width: parent.width - 12
                text: lv.plain
                wrapMode: Text.WordWrap
                color: Colors.label2
                font.family: Appearance.font
                font.pixelSize: Math.max(14, lv.pixelSize - 8)
                lineHeight: 1.35
            }
        }

        Rectangle {
            visible: lv.synced || lv.status === "plain"
            anchors.top: parent.top
            width: parent.width
            height: parent.height * 0.2
            gradient: Gradient {
                GradientStop { position: 0; color: lv.fadeColor }
                GradientStop { position: 1; color: Qt.alpha(lv.fadeColor, 0) }
            }
        }
        Rectangle {
            visible: lv.synced || lv.status === "plain"
            anchors.bottom: parent.bottom
            width: parent.width
            height: parent.height * 0.22
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(lv.fadeColor, 0) }
                GradientStop { position: 1; color: lv.fadeColor }
            }
        }

        Text {
            id: lyricsMessage
            anchors.centerIn: parent
            visible: !lv.synced && lv.status !== "plain"
            text: lv.status === "loading" ? "Finding lyrics…"
                : lv.status === "instrumental" ? "Instrumental ♪"
                : (lv.status === "none" || lv.status === "error") ? "No lyrics found"
                : ""
            color: Colors.label2
            font.family: Appearance.font
            font.pixelSize: 15

            SequentialAnimation on opacity {
                running: lv.status === "loading"
                loops: Animation.Infinite
                NumberAnimation { to: 0.35; duration: Motion.panel(700); easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: Motion.panel(700); easing.type: Easing.InOutSine }
                onStopped: lyricsMessage.opacity = 1
            }
        }
    }

    // Image with properly rounded corners.
    component RoundedImage: Item {
        id: ri
        property alias source: img.source
        property alias status: img.status
        property real radius: Theme.r(16)

        G2Rect {
            anchors.fill: parent
            radius: ri.radius
            color: Colors.surface2
        }
        G2Rect {
            id: riMask
            anchors.fill: parent
            radius: ri.radius
            visible: false
            layer.enabled: true
        }
        Image {
            id: img
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
            sourceSize: Qt.size(ri.width * 2, ri.height * 2)
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            maskEnabled: true
            maskSource: riMask
            opacity: img.status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
    }

    // Horizontal slider with icon and live percentage. Drags are throttled before they hit the system.
    component ControlSlider: Item {
        id: cs
        property string glyph: ""
        property string altGlyph: ""
        property bool showAlt: false
        property real value: 0
        property bool available: true
        property real dragValue: 0
        property bool dragging: false
        property bool dirty: false
        readonly property real shown: dragging ? dragValue : value
        property real animated: shown
        signal commit(real v)
        signal iconClicked()

        height: 36
        opacity: available ? 1 : 0.4
        enabled: available
        Behavior on opacity { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        Behavior on animated {
            enabled: !cs.dragging
            NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }

        Timer {
            interval: 80
            repeat: true
            running: cs.dragging
            onTriggered: {
                if (cs.dirty) {
                    cs.dirty = false
                    cs.commit(cs.dragValue)
                }
            }
        }

        Item {
            id: iconBox
            width: 26
            height: 26
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            IconButton {
                anchors.centerIn: parent
                glyph: cs.glyph
                altGlyph: cs.altGlyph
                showAlt: cs.showAlt
                size: 20
                tint: Colors.wallAccent
                onClicked: cs.iconClicked()
            }
        }

        Item {
            id: track
            anchors.left: iconBox.right
            anchors.leftMargin: 12
            anchors.right: pct.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            height: 18
            property bool active: hit.containsMouse || hit.pressed

            G2Rect {
                x: Math.min(parent.width, parent.width * cs.animated + 6)
                width: Math.max(0, parent.width - x)
                anchors.verticalCenter: parent.verticalCenter
                height: 10
                radius: height / 2
                color: M3.primaryContainer
            }
            G2Rect {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width * cs.animated - 6)
                height: 10
                radius: height / 2
                color: M3.primary
            }
            G2Rect {
                width: hit.pressed ? 2 : 4
                height: 18
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(parent.width - width, parent.width * cs.animated - width / 2))
                color: M3.primary
                Behavior on width { NumberAnimation { duration: Motion.panel(100) } }
            }

            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor

                function update(x) {
                    cs.dragValue = Math.max(0, Math.min(1, x / width))
                    cs.dirty = true
                }

                onPressed: mouse => {
                    cs.dragging = true
                    update(mouse.x)
                }
                onPositionChanged: mouse => { if (pressed) update(mouse.x) }
                onReleased: {
                    cs.dirty = false
                    cs.commit(cs.dragValue)
                    cs.dragging = false
                }
                onCanceled: cs.dragging = false
            }
        }

        Text {
            id: pct
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            horizontalAlignment: Text.AlignRight
            text: Math.round(cs.shown * 100) + "%"
            color: Colors.fg
            font.family: Appearance.font
            font.pixelSize: 11
        }
    }

    component PillSwitch: G2Rect {
        id: sw
        property bool checked: false
        signal toggled()

        width: 46
        height: 28
        radius: height / 2
        color: checked ? M3.primary : M3.surfaceContainerHigh
        border.width: checked ? 0 : 2
        border.color: M3.outline
        Behavior on color { ColorAnimation { duration: Motion.panel(200) } }

        G2Rect {
            width: swArea.pressed ? 24 : (sw.checked ? 20 : 14)
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: (sw.checked ? sw.width - 14 : 14) - width / 2
            color: sw.checked ? M3.primaryText : M3.outline
            Behavior on x { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
            Behavior on width { NumberAnimation { duration: Motion.panel(150) } }
            Behavior on color { ColorAnimation { duration: Motion.panel(200) } }
        }
        MouseArea {
            id: swArea
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    // ---- calendar widgets ---------------------------------------------------------------
    // Tiny analog face that mirrors a time. With spin it free-runs (empty states).
    component MiniClock: Item {
        id: mc
        property real hour12: 12
        property real minute: 0
        property bool spin: false
        property color tint: Colors.wallAccent
        property color ink: Colors.fg
        width: 36
        height: 36

        NumberAnimation {
            target: mc
            property: "minute"
            from: 0
            to: 720
            duration: Motion.panel(9000)
            loops: Animation.Infinite
            running: mc.spin && mc.visible
        }

        G2Rect {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: Math.max(1.5, mc.width * 0.06)
            border.color: mc.tint
            Behavior on border.color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        Item {
            x: mc.width / 2
            y: mc.height / 2
            width: 0
            height: 0
            rotation: ((mc.hour12 % 12) + mc.minute / 60) * 30
            Behavior on rotation { enabled: !mc.spin; RotationAnimation { direction: RotationAnimation.Shortest; duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            G2Rect { x: -mc.width * 0.04; y: -mc.height * 0.27; width: mc.width * 0.08; height: mc.height * 0.27; radius: width / 2; color: mc.ink }
        }
        Item {
            x: mc.width / 2
            y: mc.height / 2
            width: 0
            height: 0
            rotation: mc.minute * 6
            Behavior on rotation { enabled: !mc.spin; RotationAnimation { direction: RotationAnimation.Shortest; duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            G2Rect { x: -mc.width * 0.025; y: -mc.height * 0.38; width: mc.width * 0.05; height: mc.height * 0.38; radius: width / 2; color: mc.tint }
        }
        G2Rect {
            anchors.centerIn: parent
            width: mc.width * 0.12
            height: width
            radius: width / 2
            color: mc.tint
        }
    }

    // Small pill used for the one-tap time presets.
    component TimeChip: G2Rect {
        id: tc
        property string label: ""
        property bool active: false
        signal clicked()

        height: 28
        width: tcText.implicitWidth + 24
        radius: M3.cornerS
        color: active ? M3.primaryContainer : "transparent"
        border.width: Preferences.bw(active ? 0 : 1)
        border.color: M3.outlineVariant
        Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        StateLayer { radius: tc.radius; hovered: tcArea.containsMouse; pressed: tcArea.pressed }
        Text {
            id: tcText
            anchors.centerIn: parent
            text: tc.label
            color: tc.active ? M3.primaryContainerText : M3.surfaceText
            font.family: Appearance.font
            font.pixelSize: 11
            Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        MouseArea {
            id: tcArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tc.clicked()
        }
    }

    // Analog clock time picker: drag the hand for the hour, it glides on to the minutes.
    // It only edits through signals, so whoever spawns it owns the time.
    component ClockPicker: Item {
        id: cp
        property bool shown: false
        property int hour12: 12
        property int minute: 0
        property bool pm: false
        property string mode: "hour"
        property bool dragging: false
        property real rv: shown ? 1 : 0
        property real swap: 1
        signal hourPicked(int value)
        signal minutePicked(int value)
        signal pmPicked(bool value)
        signal dismissed()

        function stepValue(delta) {
            if (mode === "hour") hourPicked((((hour12 - 1 + delta) % 12) + 12) % 12 + 1)
            else minutePicked((((minute + delta) % 60) + 60) % 60)
        }

        anchors.fill: parent
        z: 20
        visible: rv > 0.01
        enabled: shown
        Behavior on rv {
            NumberAnimation {
                duration: Motion.panel(cp.shown ? 440 : 200)
                easing.type: Easing.BezierSpline; easing.bezierCurve: cp.shown ? Motion.spring : Motion.accel
            }
        }
        onShownChanged: {
            if (shown) {
                mode = "hour"
                forceActiveFocus()
            }
        }
        onModeChanged: swapAnim.restart()

        NumberAnimation { id: swapAnim; target: cp; property: "swap"; from: 0; to: 1; duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        Timer { id: advance; interval: 260; onTriggered: cp.mode = "minute" }

        Keys.onEscapePressed: cp.dismissed()
        Keys.onReturnPressed: cp.dismissed()
        Keys.onEnterPressed: cp.dismissed()
        Keys.onLeftPressed: cp.stepValue(-1)
        Keys.onDownPressed: cp.stepValue(-1)
        Keys.onRightPressed: cp.stepValue(1)
        Keys.onUpPressed: cp.stepValue(1)
        Keys.onTabPressed: cp.mode = cp.mode === "hour" ? "minute" : "hour"
        Keys.onBacktabPressed: cp.mode = cp.mode === "hour" ? "minute" : "hour"
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_A) cp.pmPicked(false)
            else if (event.key === Qt.Key_P) cp.pmPicked(true)
        }

        G2Rect {
            anchors.fill: parent
            radius: Theme.r(16)
            color: Colors.bg
            opacity: 0.74 * Math.min(1, cp.rv)
            MouseArea {
                anchors.fill: parent
                enabled: cp.shown
                onClicked: cp.dismissed()
            }
        }

        G2Rect {
            id: card
            width: 296
            height: 372
            anchors.centerIn: parent
            radius: Theme.r(22)
            color: Colors.surface2
            border.width: Preferences.bw(1)
            border.color: Colors.hairline
            opacity: Math.min(1, cp.rv)
            scale: 0.7 + 0.3 * cp.rv
            MouseArea { anchors.fill: parent }

            // digital readout: tap a number to jump between hour and minute
            Row {
                y: 16
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Item {
                    width: 76
                    height: 62
                    G2Rect {
                        anchors.fill: parent
                        radius: Theme.r(16)
                        color: Colors.wallAccent
                        opacity: cp.mode === "hour" ? 0.22 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    RollText {
                        anchors.centerIn: parent
                        text: String(cp.hour12)
                        size: 44
                        family: Appearance.font
                        tint: cp.mode === "hour" ? Colors.wallAccent : Colors.fg
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cp.mode = "hour"
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: ":"
                    color: Colors.label2
                    font.family: Appearance.font
                    font.pixelSize: 40
                }
                Item {
                    width: 76
                    height: 62
                    G2Rect {
                        anchors.fill: parent
                        radius: Theme.r(16)
                        color: Colors.wallAccent
                        opacity: cp.mode === "minute" ? 0.22 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    RollText {
                        anchors.centerIn: parent
                        text: (cp.minute < 10 ? "0" : "") + cp.minute
                        size: 44
                        family: Appearance.font
                        tint: cp.mode === "minute" ? Colors.wallAccent : Colors.fg
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cp.mode = "minute"
                    }
                }
                G2Rect {
                    width: 54
                    height: 62
                    radius: Theme.r(16)
                    color: Colors.fill2

                    G2Rect {
                        x: 4
                        y: cp.pm ? 32 : 4
                        width: parent.width - 8
                        height: 26
                        radius: Theme.r(12)
                        color: Colors.wallAccent
                        Behavior on y { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    Item {
                        x: 4
                        y: 4
                        width: parent.width - 8
                        height: 26
                        Text {
                            anchors.centerIn: parent
                            text: "AM"
                            color: cp.pm ? Colors.fg : Colors.bg
                            font.family: Appearance.font
                            font.pixelSize: 13
                            font.bold: true
                            Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cp.pmPicked(false) }
                    }
                    Item {
                        x: 4
                        y: 32
                        width: parent.width - 8
                        height: 26
                        Text {
                            anchors.centerIn: parent
                            text: "PM"
                            color: cp.pm ? Colors.bg : Colors.fg
                            font.family: Appearance.font
                            font.pixelSize: 13
                            font.bold: true
                            Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cp.pmPicked(true) }
                    }
                }
            }

            // the dial
            Item {
                id: dial
                y: 92
                width: 216
                height: 216
                anchors.horizontalCenter: parent.horizontalCenter

                G2Rect {
                    anchors.fill: parent
                    radius: width / 2
                    color: Colors.fill2
                }

                Repeater {
                    model: 12
                    delegate: Text {
                        required property int index
                        readonly property real a: index * Math.PI / 6
                        x: dial.width / 2 + 82 * Math.sin(a) - width / 2
                        y: dial.height / 2 - 82 * Math.cos(a) - height / 2
                        text: cp.mode === "hour" ? (index === 0 ? "12" : String(index)) : ((index * 5 < 10 ? "0" : "") + index * 5)
                        color: Colors.fg
                        font.family: Appearance.font
                        font.pixelSize: 14
                        opacity: cp.swap
                        scale: 0.6 + 0.4 * cp.swap
                    }
                }

                Item {
                    id: hand
                    x: dial.width / 2
                    y: dial.height / 2
                    width: 0
                    height: 0
                    rotation: cp.mode === "hour" ? (cp.hour12 % 12) * 30 : cp.minute * 6
                    Behavior on rotation {
                        RotationAnimation {
                            direction: RotationAnimation.Shortest
                            duration: Motion.panel(cp.dragging ? 60 : 320)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.decel
                        }
                    }
                    G2Rect { x: -1.5; y: -82; width: 3; height: 82; radius: Theme.r(1.5); color: Colors.wallAccent }
                    G2Rect {
                        x: -19
                        y: -101
                        width: 38
                        height: 38
                        radius: Theme.r(16)
                        color: Colors.wallAccent
                        scale: cp.dragging ? 1.12 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        Text {
                            anchors.centerIn: parent
                            rotation: -hand.rotation
                            text: cp.mode === "hour" ? String(cp.hour12) : ((cp.minute < 10 ? "0" : "") + cp.minute)
                            color: Colors.bg
                            font.family: Appearance.font
                            font.pixelSize: 14
                            font.bold: true
                        }
                    }
                }
                G2Rect {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: Theme.r(5)
                    color: Colors.wallAccent
                }

                MouseArea {
                    anchors.fill: parent
                    function apply(mx, my) {
                        const dx = mx - width / 2
                        const dy = my - height / 2
                        if (dx * dx + dy * dy < 100) return
                        let deg = Math.atan2(dx, -dy) * 180 / Math.PI
                        if (deg < 0) deg += 360
                        if (cp.mode === "hour") {
                            const h = Math.round(deg / 30) % 12
                            cp.hourPicked(h === 0 ? 12 : h)
                        } else {
                            cp.minutePicked(Math.round(deg / 6) % 60)
                        }
                    }
                    onPressed: function(mouse) {
                        advance.stop()
                        cp.dragging = true
                        apply(mouse.x, mouse.y)
                    }
                    onPositionChanged: function(mouse) { if (pressed) apply(mouse.x, mouse.y) }
                    onReleased: {
                        cp.dragging = false
                        if (cp.mode === "hour") advance.restart()
                    }
                    onWheel: function(wheel) { cp.stepValue(wheel.angleDelta.y > 0 ? 1 : -1) }
                }
            }

            G2Rect {
                x: 16
                y: 318
                width: parent.width - 32
                height: 40
                radius: Theme.r(22)
                color: Colors.wallAccent
                scale: doneArea.pressed ? 0.95 : (doneArea.containsMouse ? 1.03 : 1)
                Behavior on scale { NumberAnimation { duration: Motion.panel(190); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Text {
                    anchors.centerIn: parent
                    text: "Set  " + cp.hour12 + ":" + (cp.minute < 10 ? "0" : "") + cp.minute + " " + (cp.pm ? "PM" : "AM")
                    color: Colors.bg
                    font.family: Appearance.font
                    font.pixelSize: 14
                    font.bold: true
                }
                MouseArea {
                    id: doneArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cp.dismissed()
                }
            }
        }
    }

    function setVolume(v) {
        volume = Math.max(0, Math.min(1, v))
        if (volume >= 0.995 && !volEgg) { volEgg = true; eggFlash("this one goes to eleven") }
        else if (volume < 0.9) volEgg = false
        Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", volume.toFixed(2)])
    }

    function toggleMute() {
        muted = !muted
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
    }

    function setBrightness(v) {
        brightness = Math.max(0.05, Math.min(1, v))
        Quickshell.execDetached(["brightnessctl", "set", Math.round(brightness * 100) + "%"])
    }

    // Eye protection = warm colour temperature through hyprsunset, stopped by killing the process.
    function restartEye() {
        eyeStartTimer.stop()
        eyeFilter.running = false
        if (eyeProtection) eyeStartTimer.restart()
    }

    function setEye(on) {
        eyeProtection = on
        restartEye()
        saveProfile()
    }

    function setEyeLevel(index) {
        eyeLevel = index
        if (eyeProtection) restartEye()
        saveProfile()
    }

    function deviceGlyph(icon) {
        const i = String(icon || "").toLowerCase()
        if (i.includes("headphone") || i.includes("headset")) return "󰋋"
        if (i.includes("speaker") || i.includes("audio-card") || i.includes("usb")) return "󰓃"
        if (i.includes("mouse")) return "󰍽"
        if (i.includes("keyboard")) return "󰌌"
        if (i.includes("gaming") || i.includes("joystick") || i.includes("gamepad")) return "󰊴"
        if (i.includes("phone")) return "󰏲"
        return "󰂯"
    }

    // ---- seeking -------------------------------------------------------------------------
    function seekBegin() { seekInProgress = true }
    function seekMove(position) { trackPosition = position }
    function seekFinish(commit) {
        seekInProgress = false
        if (commit) commitSeek()
    }
    function seekToTime(seconds) {
        trackPosition = Math.max(0, seconds)
        commitSeek()
    }

    // ---- lyrics --------------------------------------------------------------------------
    function fetchLyrics() {
        lyricsLines = []
        lyricsPlain = ""
        if (!trackTitle.length || trackTitle === "Nothing playing") {
            lyricsStatus = "idle"
            lyricsFor = ""
            return
        }
        lyricsStatus = "loading"
        lyricsFor = trackTitle
        lyricsTimer.restart()
    }

    // ---- timer ---------------------------------------------------------------------------
    function pad2(n) { return String(n).padStart(2, "0") }

    function tr(en, ja) { return jp ? ja : en }

    function dayName(d, abbr) {
        const n = d.getDay()
        if (jp) return abbr ? jpDays[n].charAt(0) : jpDays[n]
        return Qt.formatDate(d, abbr ? "ddd" : "dddd")
    }

    function monthYear(d) {
        return jp ? d.getFullYear() + "年" + (d.getMonth() + 1) + "月" : Qt.formatDate(d, "MMMM yyyy")
    }

    function dateShort(d) {
        return jp ? (d.getMonth() + 1) + "月" + d.getDate() + "日(" + dayName(d, true) + ")"
                  : Qt.formatDate(d, "ddd, dd MMM")
    }

    function dateLong(d) {
        return jp ? d.getFullYear() + "年" + (d.getMonth() + 1) + "月" + d.getDate() + "日 " + dayName(d, false)
                  : Qt.formatDate(d, "dddd, dd MMMM yyyy")
    }

    function eggFlash(text) { eggText = text; eggAnim.restart() }
    function confetti(rainbow) { confettiRainbow = !!rainbow; confettiAnim.restart() }
    function matrixRain() { rainAnim.restart() }

    // little star burst centred on any item
    function sparkle(item) {
        const p = item.mapToItem(popup, item.width / 2, item.height / 2)
        sparkX = p.x
        sparkY = p.y
        sparkAnim.restart()
    }

    // tapping the relative-day pill ("Today") over and over
    function relTap() {
        relTaps += 1
        relReset.restart()
        if (relTaps >= 5) {
            relTaps = 0
            sparkle(relPill)
            eggFlash(tr("hey, ", "ほら、") + dateLong(selectedDate))
        }
    }

    // tapping a page title over and over
    function titleTap() {
        titleTaps += 1
        titleReset.restart()
        if (titleTaps >= 5) {
            titleTaps = 0
            titleSpin.restart()
            eggFlash(tr(
                ["this is a calendar, genius", "yes, that's music", "it's a clock. it tells time", "yes, that's your screen time",
                 "that's you, by the way", "yes, i'm cute", "windows, not Windows"][page],
                ["これはカレンダーです", "はい、音楽です", "時計です。時間を教えます", "はい、画面時間です",
                 "あなたです", "かわいいでしょ", "ウィンドウです"][page]))
        }
    }

    // banner taps: three quick ones glide it to the middle, a slower one opens the editor
    function bannerTap() {
        bannerTaps += 1
        if (bannerTaps >= 3) {
            bannerTaps = 0
            bannerEdit.stop()
            bannerFly.restart()
        } else {
            bannerEdit.restart()
        }
    }
    function planeFly() {
        const p = airTile.mapToItem(popup, airTile.width / 2, airTile.height / 2)
        planeOx = p.x
        planeOy = p.y
        planeAnim.restart()
    }

    // Out along an upper arc, back along a lower one, landing where it took off.
    function planePos(t) {
        const u = Math.sin(Math.PI * t)
        return { x: planeOx + 340 * u, y: planeOy - 190 * u - 80 * Math.sin(2 * Math.PI * t) }
    }

    function capTap() {
        cartAnim.restart()
        capTaps += 1
        capReset.restart()
        if (capTaps >= 5) {
            capTaps = 0
            timeWarpAnim.restart()
            eggFlash("time flies")
        }
    }

    function dateEgg(d) {
        const m = d.getMonth() + 1, day = d.getDate()
        if (m === 9 && day === 21) return "Do you remember?"
        if (m === 5 && day === 4) return "May the 4th"
        if (m === 3 && day === 14) return "3.14159…"
        if (m === 10 && day === 31) return "Spooky"
        if (m === 12 && day === 25) return "Ho ho ho"
        if (m === 1 && day === 1) return "Fresh start"
        if (m === 2 && day === 29) return "Leap day"
        if (m === 4 && day === 1) return "Trust no one"
        if (day === 13 && d.getDay() === 5) return "Unlucky?"
        return ""
    }

    function rainString(seed) {
        const g = "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿ01"
        let s = ""
        for (let i = 0; i < 9; i++) s += g.charAt((seed * 7 + i * 5) % g.length) + "\n"
        return s
    }

    // Letters typed anywhere in the drawer (outside text fields) feed a small buffer.
    function eggKey(ch) {
        typed = (typed + ch).slice(-12)
        const hit = function(w) { return typed.endsWith(w) }
        if (hit("party")) { confetti(true); eggFlash("party time"); typed = "" }
        else if (hit("matrix")) { matrixRain(); eggFlash("follow the white rabbit"); typed = "" }
        else if (hit("ohayo")) { eggFlash("おはよう ☀"); typed = "" }
        else if (hit("hack")) { eggFlash("i'm in"); typed = "" }
        else if (hit("sudo")) { eggFlash("this incident will be reported"); typed = "" }
        else if (hit("arch")) { eggFlash("btw, i use arch"); typed = "" }
        else if (hit("vim")) { eggFlash("how do i exit this?"); typed = "" }
        else if (hit("uwu")) { eggFlash("we don't talk about that"); typed = "" }
    }

    function clockNumeral(i) {
        const set = clockNumeralSets[clockStyle] || []
        return set.length ? set[i] : ""
    }

    function clockText() {
        const h = now.getHours()
        const sec = showSeconds ? ":" + pad2(now.getSeconds()) : ""
        if (clock24h) return pad2(h) + ":" + pad2(now.getMinutes()) + sec
        const h12 = h % 12 === 0 ? 12 : h % 12
        if (jp) return (h >= 12 ? "午後 " : "午前 ") + h12 + ":" + pad2(now.getMinutes()) + sec
        return h12 + ":" + pad2(now.getMinutes()) + sec + (h >= 12 ? " PM" : " AM")
    }

    function dayProgress() {
        return (now.getHours() * 3600 + now.getMinutes() * 60 + now.getSeconds()) / 86400
    }

    function setClockStyle(v) { clockStyle = ((v % 4) + 4) % 4; saveProfile() }
    function setClock24h(v) { Preferences.setClock24h(v); saveProfile() }
    function setShowSeconds(v) { showSeconds = v; saveProfile() }

    function clearCompletedTasks() {
        for (let i = todoModel.count - 1; i >= 0; i--)
            if (todoModel.get(i).status === "Completed") todoModel.remove(i)
        saveTasks()
    }

    function toggleShuffle() {
        shuffleOn = !shuffleOn
        shuffleSet.command = ["playerctl", "shuffle", shuffleOn ? "On" : "Off"]
        shuffleSet.running = true
    }

    function cycleLoop() {
        loopMode = loopMode === "None" ? "Playlist" : (loopMode === "Playlist" ? "Track" : "None")
        loopSet.command = ["playerctl", "loop", loopMode]
        loopSet.running = true
    }

    function timerText(seconds) {
        const v = Math.max(0, Math.ceil(Number(seconds) || 0))
        const h = Math.floor(v / 3600)
        const m = Math.floor((v % 3600) / 60)
        const s = v % 60
        return h > 0 ? h + ":" + pad2(m) + ":" + pad2(s) : pad2(m) + ":" + pad2(s)
    }

    function setTimer(seconds) {
        timerTotal = Math.max(10, Math.min(21600, Math.round(seconds)))
        if (timerTotal === 2520 && opened) eggFlash("the answer, probably")
        timerRemaining = timerTotal
        timerRunning = false
        timerFinished = false
        timerEndsAt = 0
    }

    function adjustTimer(delta) {
        if (timerRunning) {
            timerEndsAt += delta * 1000
            timerTotal = Math.max(60, Math.min(21600, timerTotal + delta))
            tickTimer()
        } else {
            setTimer(Math.max(60, Math.min(21600, timerTotal + delta)))
        }
    }

    function toggleTimer() {
        if (timerRunning) {
            timerRemaining = Math.max(0, (timerEndsAt - Date.now()) / 1000)
            timerRunning = false
            timerEndsAt = 0
            return
        }
        if (timerFinished || timerRemaining <= 0) {
            timerRemaining = timerTotal
            timerFinished = false
        }
        timerEndsAt = Date.now() + timerRemaining * 1000
        timerRunning = true
    }

    function resetTimer() { setTimer(timerTotal) }

    function tickTimer() {
        if (!timerRunning) return
        const left = (timerEndsAt - Date.now()) / 1000
        if (left > 0) {
            timerRemaining = left
            return
        }
        timerRemaining = 0
        timerRunning = false
        timerFinished = true
        if (opened) confetti(false)
        timerEndsAt = 0
        Quickshell.execDetached(["sh", "-c",
            'notify-send -u critical -i alarm-symbolic "Timer finished" "' + timerText(timerTotal) + ' is up"; '
            + 'paplay ${RICE_SOUNDS:-/usr/share/sounds}/freedesktop/stereo/alarm-clock-elapsed.oga 2>/dev/null '
            + '|| paplay ${RICE_SOUNDS:-/usr/share/sounds}/freedesktop/stereo/complete.oga 2>/dev/null'])
    }

    // ---- quick settings ------------------------------------------------------------------
    function quickToggle(name) {
        if (name === "wifi") {
            quickWifi = !quickWifi
            Quickshell.execDetached(["nmcli", "radio", "wifi", quickWifi ? "on" : "off"])
        } else if (name === "bluetooth") {
            quickBluetooth = !quickBluetooth
            Quickshell.execDetached(["bluetoothctl", "power", quickBluetooth ? "on" : "off"])
        } else if (name === "airplane") {
            quickAirplane = !quickAirplane
            Quickshell.execDetached(["rfkill", quickAirplane ? "block" : "unblock", "all"])
            if (opened) planeFly()
        } else if (name === "mic") {
            quickMicOn = !quickMicOn
            Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", quickMicOn ? "0" : "1"])
        } else if (name === "powersaver") {
            quickPowerSaver = !quickPowerSaver
            Quickshell.execDetached(["powerprofilesctl", "set", quickPowerSaver ? "power-saver" : "balanced"])
        }
        quickRefreshTimer.restart()
    }

    // Screenshots go through your ScreenshotTool: qs ipc call screenshot region | fullscreen.
    // The drawer closes first so it isn't in the picture.
    function screenshot(mode) {
        close()
        Quickshell.execDetached(["sh", "-c", "sleep 0.45; qs ipc call screenshot " + mode])
    }

    // Opens your ConnectionPanel on the Wi-Fi or Bluetooth page.
    function openConnection(which) {
        // No close-wait-open: the connection panel morphs straight out of the drawer.
        Quickshell.execDetached(["qs", "ipc", "call", "connectionpanel", which])
    }

    // Opens the notification history panel (NotificationCenter.qml). Like openConnection(),
    // the drawer stays open so the panel morphs straight out of it.
    function openNotifications() {
        Quickshell.execDetached(["qs", "ipc", "call", "notifications", "open"])
    }

    function lockScreen() {
        close()
        Quickshell.execDetached(["sh", "-c", "sleep 0.3; " + root.lockCommand])
    }

    function uptimeLong(seconds) {
        const s = Math.max(0, Math.floor(Number(seconds) || 0))
        const d = Math.floor(s / 86400)
        const h = Math.floor((s % 86400) / 3600)
        const m = Math.floor((s % 3600) / 60)
        const plural = (n, word) => n + " " + word + (n === 1 ? "" : "s")
        if (d > 0) return "up " + plural(d, "day") + ", " + plural(h, "hour")
        if (h > 0) return "up " + plural(h, "hour") + ", " + plural(m, "minute")
        return "up " + plural(m, "minute")
    }

    // The settings menu is its own window (SettingsPanel.qml); ask it to open.
    function openSettings() {
        close()
        Quickshell.execDetached(["sh", "-c", "sleep 0.35; qs ipc call settings open"])
    }

    // The power tray is its own window (PowerMenu.qml); ask it to open.
    function openPowerMenu() {
        close()
        Quickshell.execDetached(["sh", "-c", "sleep 0.35; qs ipc call powermenu open"])
    }

    // ---- screen time ---------------------------------------------------------------------
    // Stop the tracker first so it cannot write its old in-memory totals back over the cleared
    // data, wipe the saved history, then start it again from zero.
    function clearScreenTime() {
        confirmClear = false
        screenTimeToday = "Starting tracker…"
        screenTimeHours = Array(24).fill(0)
        screenTimeHalfHours = Array(48).fill(0)
        screenTimeTotalSeconds = 0
        screenTimeAverageSeconds = 0
        screenTimeApps = []
        screenTimePeriodRows = ({ hourly: [], daily: [], weekly: [], monthly: [], yearly: [] })
        clearPending = true
        if (screenTimeTracker.running) screenTimeTracker.running = false
        else clearScreenTimeData.running = true
    }

    function bytesText(bytes) {
        const gb = Number(bytes) / 1073741824
        if (gb >= 1000) return (gb / 1024).toFixed(1) + " TB"
        return gb >= 100 ? Math.round(gb) + " GB" : gb.toFixed(1) + " GB"
    }

    function uptimeText(seconds) {
        const s = Math.max(0, Math.floor(Number(seconds) || 0))
        const d = Math.floor(s / 86400)
        const h = Math.floor((s % 86400) / 3600)
        const m = Math.floor((s % 3600) / 60)
        if (d > 0) return d + "d " + h + "h"
        if (h > 0) return h + "h " + m + "m"
        return m + "m"
    }

    function greeting() {
        const h = now.getHours()
        return h < 5 ? "STILL UP" : h < 12 ? "GOOD MORNING" : h < 17 ? "GOOD AFTERNOON" : h < 22 ? "GOOD EVENING" : "GOOD NIGHT"
    }

    function avatarSource() {
        let p = String(profileAvatar || "").trim()
        if (!p.length) return ""
        if (p.startsWith("~")) p = Quickshell.env("HOME") + p.slice(1)
        if (p.startsWith("/")) return "file://" + p
        return p
    }

    function syncProfileFields() {
        nameField.text = profileName
        handleField.text = profileHandle
        bioField.text = profileBio
        avatarField.text = profileAvatar
        asciiField.text = profileAscii
    }

    function loadProfile() {
        try {
            const p = JSON.parse(profileFile.text())
            if (p && typeof p === "object") {
                if (typeof p.name === "string") profileName = p.name
                if (typeof p.handle === "string") profileHandle = p.handle
                if (typeof p.bio === "string") profileBio = p.bio
                if (typeof p.avatar === "string") profileAvatar = p.avatar
                if (typeof p.ascii === "string") profileAscii = p.ascii
                if (typeof p.eye === "boolean") eyeProtection = p.eye
                if (Number.isInteger(p.warmth)) eyeLevel = Math.max(0, Math.min(2, p.warmth))
                if (Number.isInteger(p.clockStyle)) clockStyle = ((p.clockStyle % 4) + 4) % 4
                if (typeof p.showSeconds === "boolean") showSeconds = p.showSeconds
            }
        } catch (error) {
            console.warn("Profile file could not be parsed:", error)
        }
        syncProfileFields()
        if (eyeProtection) restartEye()
    }

    function saveProfile() {
        profileFile.setText(JSON.stringify({
            name: profileName,
            handle: profileHandle,
            bio: profileBio,
            avatar: profileAvatar,
            ascii: profileAscii,
            eye: eyeProtection,
            warmth: eyeLevel,
            clockStyle: clockStyle,
            showSeconds: showSeconds
        }, null, 2))
    }

    function beginEdit() {
        syncProfileFields()
        profileEditing = true
        nameField.forceActiveFocus()
    }

    function cancelEdit() {
        profileEditing = false
        syncProfileFields()
        overlay.forceActiveFocus()
    }

    function commitEdit() {
        profileName = nameField.text.trim()
        profileHandle = handleField.text.trim()
        profileBio = bioField.text.trim()
        profileAvatar = avatarField.text.trim()
        // Keep the art's leading spaces; only drop blank lines before it and whitespace after it.
        profileAscii = asciiField.text.replace(/\r/g, "").replace(/^(?:[ \t]*\n)+/, "").replace(/\s+$/, "")
        profileEditing = false
        saveProfile()
        overlay.forceActiveFocus()
    }

    function refreshTaskStats() {
        let done = 0
        for (let i = 0; i < todoModel.count; i++)
            if (todoModel.get(i).status === "Completed") done++
        tasksDone = done
        tasksTotal = todoModel.count
    }

    function statusGlyph(status) {
        if (status === "In progress") return "◐"
        if (status === "Completed") return "●"
        return "○"
    }

    function statusFromGlyph(index) {
        return index === 2 ? "Completed" : index === 1 ? "In progress" : "To do"
    }

    function durationText(seconds) {
        const value = Math.max(0, Math.floor(Number(seconds) || 0))
        const hours = Math.floor(value / 3600)
        const minutes = Math.floor((value % 3600) / 60)
        const secs = value % 60
        return String(hours).padStart(2, "0") + ":" + String(minutes).padStart(2, "0") + ":" + String(secs).padStart(2, "0")
    }

    function formatTrackTime(seconds) {
        const value = Math.max(0, Math.floor(Number(seconds) || 0))
        const minutes = Math.floor(value / 60)
        const remaining = value % 60
        return minutes + ":" + String(remaining).padStart(2, "0")
    }

    function commitSeek() {
        if (trackDuration <= 0)
            return

        lastSeekAt = Date.now()
        seekCommand.command = [
            "playerctl",
            "position",
            String(Math.max(0, Math.min(trackDuration, trackPosition)))
        ]
        seekCommand.running = true
    }

    function appIcon(appId) {
        const key = String(appId || "").toLowerCase()
        if (key.includes("kitty")) return " 󰆍 "
        if (key.includes("zen")) return "󰖟 "
        if (key.includes("spotify")) return "󰓇 "
        if (key.includes("kitty -- nvim") || key.includes("codium")) return " "
        if (key.includes("obsidian")) return "󰠮 "
        if (key.includes("nautilus") || key.includes("thunar")) return "󰉋 "
        return " 󰆍 "
    }

    function durationShort(seconds) {
        const value = Math.max(0, Math.floor(Number(seconds) || 0))
        const hours = Math.floor(value / 3600)
        const minutes = Math.floor((value % 3600) / 60)
        if (hours > 0) return hours + "h " + minutes + "m"
        return Math.max(1, minutes) + "m"
    }

    property int clockStyle: 0
    // Numeral sets for the analog clock (index = clockStyle; style 0 draws ticks only).
    property var clockNumeralSets: [
        [],
        ["12", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"],
        ["XII", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI"],
        ["十二", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一"]
    ]

    function updateClock() {
        const d = new Date()
        clockSeconds = d.getSeconds() + d.getMilliseconds() / 1000
        clockMinutes = d.getMinutes() + clockSeconds / 60
        clockHours = (d.getHours() % 12) + clockMinutes / 60
    }

    // Exponential smoothing: bars rise fast and fall gently.
    function stepCava(dt) {
        const target = cavaTarget
        let smooth = cavaSmooth
        if (smooth.length !== target.length) {
            smooth = new Array(target.length).fill(0)
            cavaSmooth = smooth
        }
        const up = 1 - Math.exp(-dt * 26)
        const down = 1 - Math.exp(-dt * 7)
        for (let i = 0; i < target.length; i++) {
            const t = target[i]
            smooth[i] += (t - smooth[i]) * (t > smooth[i] ? up : down)
        }
    }

    function toggle() {
        if (opened) close()
        else open()
    }

    function open() {
        closeTimer.stop()
        windowVisible = true
        opened = true
        updateClock()
        metadata.running = true
        playback.running = true
        if (page === 0) waveAnim.restart()
        if (page === 6) { seedWorkspaces(); wsWaveAnim.restart() }
        if (page === 5) Weather.refreshIfStale()
        const lateHour = new Date().getHours()
        if (lateHour >= 2 && lateHour < 5 && Math.random() < 0.3) eggFlash("go to sleep")
    }

    function close() {
        if (profileEditing) cancelEdit()
        confirmClear = false
        grabAddr = ""
        opened = false
        closeTimer.restart()
    }

    function changeMonth(delta) {
        if (monthSwap.running) {
            shownMonth = new Date(shownMonth.getFullYear(), shownMonth.getMonth() + delta, 1)
            return
        }
        pendingDelta = delta
        monthSwap.restart()
    }

    function firstWeekday() {
        return (new Date(shownMonth.getFullYear(), shownMonth.getMonth(), 1).getDay() + 6) % 7
    }

    function daysInMonth() {
        return new Date(shownMonth.getFullYear(), shownMonth.getMonth() + 1, 0).getDate()
    }

    function dayAt(index) {
        return index - firstWeekday() + 1
    }

    function validDay(index) {
        return dayAt(index) >= 1 && dayAt(index) <= daysInMonth()
    }

    function isToday(day) {
        return day === now.getDate()
            && shownMonth.getMonth() === now.getMonth()
            && shownMonth.getFullYear() === now.getFullYear()
    }

    function isSelected(day) {
        return day === selectedDate.getDate()
            && shownMonth.getMonth() === selectedDate.getMonth()
            && shownMonth.getFullYear() === selectedDate.getFullYear()
    }

    function selectDay(day) {
        selectedDate = new Date(shownMonth.getFullYear(), shownMonth.getMonth(), day)
    }

    // ---- calendar helpers: any date, reminders ------------------------------------------
    function dayStart(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }

    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
    }

    // The real date behind a grid cell, including the dimmed days of the neighbouring months.
    function cellDate(index) {
        return new Date(shownMonth.getFullYear(), shownMonth.getMonth(), dayAt(index))
    }

    function selectDate(d) {
        const target = new Date(d.getFullYear(), d.getMonth(), d.getDate())
        const delta = (target.getFullYear() - shownMonth.getFullYear()) * 12 + target.getMonth() - shownMonth.getMonth()
        selectedDate = target
        if (delta === 1 || delta === -1) changeMonth(delta)
        else if (delta !== 0) shownMonth = new Date(target.getFullYear(), target.getMonth(), 1)
    }

    function goToday() { selectDate(new Date()) }

    // keeps the last 40 samples for the sparklines
    function pushHist(list, v) {
        const out = list.concat([Math.max(0, Math.min(1, v))])
        return out.length > 40 ? out.slice(out.length - 40) : out
    }

    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
        t.setUTCDate(t.getUTCDate() + 4 - (t.getUTCDay() || 7))
        const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
        return Math.ceil(((t - y0) / 86400000 + 1) / 7)
    }

    function yearPercent(d) {
        const a = new Date(d.getFullYear(), 0, 1).getTime()
        const b = new Date(d.getFullYear() + 1, 0, 1).getTime()
        return Math.round((dayStart(d).getTime() - a) / (b - a) * 100)
    }

    function relativeDay(d) {
        const diff = Math.round((dayStart(d).getTime() - dayStart(now).getTime()) / 86400000)
        if (jp) {
            if (diff === 0) return "今日"
            if (diff === 1) return "明日"
            if (diff === 2) return "明後日"
            if (diff === -1) return "昨日"
            return diff > 0 ? diff + "日後" : (-diff) + "日前"
        }
        if (diff === 0) return "Today"
        if (diff === 1) return "Tomorrow"
        if (diff === 2) return "Day after tomorrow"
        if (diff === -1) return "Yesterday"
        return diff > 0 ? "In " + diff + " days" : (-diff) + " days ago"
    }

    function clock12(h12, m, pm) { return h12 + ":" + pad2(m) + " " + (pm ? "PM" : "AM") }

    function timeText(ms) {
        const d = new Date(ms)
        const h = d.getHours()
        if (clock24h) return pad2(h) + ":" + pad2(d.getMinutes())
        return clock12(h % 12 === 0 ? 12 : h % 12, d.getMinutes(), h >= 12)
    }

    function whenText(ms) { return Qt.formatDate(new Date(ms), "ddd, dd MMM") + " · " + timeText(ms) }

    // 12 AM is midnight and 12 PM is noon.
    function remHour24() { return (remHour % 12) + (remPM ? 12 : 0) }

    function remWhenFor(d) {
        return new Date(d.getFullYear(), d.getMonth(), d.getDate(), remHour24(), remMin, 0, 0).getTime()
    }

    function remindersOn(date) {
        const out = []
        const list = reminders
        for (let i = 0; i < list.length; i++)
            if (sameDay(new Date(list[i].when), date)) out.push(list[i])
        out.sort((x, y) => x.when - y.when)
        return out
    }

    function reminderCount(date) { return remindersOn(date).length }

    function pendingCount(date) {
        const list = remindersOn(date)
        let n = 0
        for (let i = 0; i < list.length; i++) if (!list[i].fired) n++
        return n
    }

    function upcoming(limit) {
        const out = []
        const list = reminders
        for (let i = 0; i < list.length && out.length < limit; i++)
            if (!list[i].fired) out.push(list[i])
        return out
    }

    function addReminder(text) {
        const when = remWhenFor(selectedDate)
        if (when <= Date.now()) return false
        const label = text.trim().length ? text.trim() : "Reminder"
        const next = reminders.slice()
        remSeq += 1
        next.push({ rid: Date.now() + "-" + remSeq, text: label, when: when, fired: false })
        next.sort((x, y) => x.when - y.when)
        reminders = next
        saveReminders()
        return true
    }

    function removeReminder(rid) {
        reminders = reminders.filter(r => r.rid !== rid)
        saveReminders()
    }

    function fireReminder(r, t) {
        const late = t - r.when > 120000
        Quickshell.execDetached(["notify-send", "-u", "critical", "-i", "alarm-symbolic", "--",
            (late ? "Missed reminder · " : "Reminder · ") + timeText(r.when), r.text])
        if (!late)
            Quickshell.execDetached(["sh", "-c",
                "paplay ${RICE_SOUNDS:-/usr/share/sounds}/freedesktop/stereo/message-new-instant.oga 2>/dev/null "
                + "|| paplay ${RICE_SOUNDS:-/usr/share/sounds}/freedesktop/stereo/complete.oga 2>/dev/null"])
    }

    function checkReminders() {
        const t = Date.now()
        let changed = false
        const next = reminders.map(function(r) {
            if (r.fired || r.when > t) return r
            changed = true
            fireReminder(r, t)
            return { rid: r.rid, text: r.text, when: r.when, fired: true }
        })
        if (changed) {
            reminders = next
            saveReminders()
        }
    }

    function loadReminders() {
        try {
            const saved = JSON.parse(remindersFile.text())
            if (!Array.isArray(saved)) return
            const cutoff = Date.now() - 30 * 86400000
            const out = []
            for (let i = 0; i < saved.length; i++) {
                const r = saved[i]
                if (!r || typeof r.text !== "string" || typeof r.when !== "number") continue
                if (r.fired && r.when < cutoff) continue
                out.push({ rid: String(r.rid || (r.when + "-" + i)), text: r.text, when: r.when, fired: !!r.fired })
            }
            out.sort((x, y) => x.when - y.when)
            reminders = out
        } catch (error) {
            console.warn("Clock reminders file could not be parsed:", error)
        }
        checkReminders()
    }

    function saveReminders() {
        remindersFile.setText(JSON.stringify(reminders, null, 2))
    }

    function loadTasks() {
        try {
            const saved = JSON.parse(tasksFile.text())
            if (Array.isArray(saved)) {
                todoModel.clear()
                for (let i = 0; i < saved.length; i++) {
                    if (saved[i] && typeof saved[i].task === "string") {
                        const status = typeof saved[i].status === "string"
                            ? saved[i].status
                            : (saved[i].done ? "Completed" : "To do")
                        todoModel.append({ task: saved[i].task, status: status })
                    }
                }
            }
        } catch (error) {
            console.warn("Clock tasks file could not be parsed:", error)
        }
        refreshTaskStats()
    }

    function saveTasks() {
        const saved = []
        for (let i = 0; i < todoModel.count; i++) {
            const item = todoModel.get(i)
            saved.push({ task: item.task, status: item.status })
        }
        tasksFile.setText(JSON.stringify(saved, null, 2))
        refreshTaskStats()
    }

    // ---- reactions -------------------------------------------------------------------
    onPageChanged: {
        headerAnim.restart()
        sweepAnim.restart()
        if (page === 0) { waveAnim.restart(); dayUnderline.play() }
        if (page === 6) { seedWorkspaces(); wsWaveAnim.restart() }
        if (page === 5) Weather.refreshIfStale()
        if (page === 3) rowsAnim.restart()
        if (page === 3 && screenTimeTotalSeconds > 36000) eggFlash("go touch grass")
    }
    onScreenTimePeriodChanged: rowsAnim.restart()
    onTrackTitleChanged: trackAnim.restart()

    // ---- animations living on the root ------------------------------------------------
    NumberAnimation {
        id: headerAnim
        target: root
        property: "headerReveal"
        from: 0
        to: 1
        duration: Motion.panel(320)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
    }

    NumberAnimation {
        id: trackAnim
        target: root
        property: "trackReveal"
        from: 0
        to: 1
        duration: Motion.panel(480)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
    }

    NumberAnimation {
        id: rowsAnim
        target: root
        property: "rowsReveal"
        from: 0
        to: 1
        duration: Motion.panel(560)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
    }

    SequentialAnimation {
        id: monthSwap
        ParallelAnimation {
            NumberAnimation { target: root; property: "calOpacity"; to: 0; duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
            NumberAnimation { target: root; property: "calShift"; to: -root.pendingDelta * 26; duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
        }
        ScriptAction {
            script: {
                root.shownMonth = new Date(root.shownMonth.getFullYear(), root.shownMonth.getMonth() + root.pendingDelta, 1)
                root.calShift = root.pendingDelta * 26
                root.calWave = 0
            }
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "calWave"; from: 0; to: 1; duration: Motion.panel(720); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: root; property: "calOpacity"; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: root; property: "calShift"; to: 0; duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }
    }

    NumberAnimation { id: sweepAnim; target: root; property: "pageSweep"; from: 0; to: 1; duration: Motion.panel(820); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    NumberAnimation { id: waveAnim; target: root; property: "calWave"; from: 0; to: 1; duration: Motion.panel(720); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    NumberAnimation { id: wsWaveAnim; target: root; property: "wsWave"; from: 0; to: 1; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    NumberAnimation { id: wsToastAnim; target: root; property: "wsToastT"; from: 0; to: 1; duration: Motion.panel(2300); easing.type: Easing.Linear }

    // Per-frame drivers (only run while their page is visible).
    FrameAnimation {
        running: root.playerVisible && root.playbackStatus === "Playing" && !root.seekInProgress
        onTriggered: {
            if (root.trackDuration > 0)
                root.trackPosition = Math.min(root.trackDuration, root.trackPosition + frameTime)
        }
    }

    FrameAnimation {
        running: root.opened && root.page === 1
        onTriggered: {
            root.stepCava(frameTime)
            musicCanvas.requestPaint()
        }
    }

    FrameAnimation {
        running: root.opened && root.page === 2
        onTriggered: root.updateClock()
    }

    // ---- easter egg animations ------------------------------------------------------------
    SequentialAnimation {
        id: eggAnim
        NumberAnimation { target: root; property: "eggT"; from: 0; to: 1; duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        PauseAnimation { duration: Motion.panel(1600) }
        NumberAnimation { target: root; property: "eggT"; to: 0; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
    }
    NumberAnimation { id: confettiAnim; target: root; property: "confettiT"; from: 0; to: 1; duration: Motion.panel(1500); easing.type: Easing.Linear }
    NumberAnimation { id: rainAnim; target: root; property: "rainT"; from: 0; to: 1; duration: Motion.panel(2400); easing.type: Easing.Linear }
    NumberAnimation { id: planeAnim; target: root; property: "planeT"; from: 0; to: 1; duration: Motion.panel(2000); easing.type: Easing.InOutSine }
    SequentialAnimation {
        id: timeWarpAnim
        NumberAnimation { target: root; property: "timeWarp"; from: 0; to: 720; duration: Motion.panel(1500); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
        ScriptAction { script: root.timeWarp = 0 }
    }
    Timer { id: capReset; interval: 1100; onTriggered: root.capTaps = 0 }

    // ---- more easter egg animations --------------------------------------------------------
    NumberAnimation { id: sparkAnim; target: root; property: "sparkT"; from: 0; to: 1; duration: Motion.panel(650); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
    SequentialAnimation {
        id: bannerFly
        NumberAnimation { target: root; property: "bannerT"; from: 0; to: 1; duration: Motion.panel(560); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
        PauseAnimation { duration: Motion.panel(900) }
        NumberAnimation { target: root; property: "bannerT"; to: 0; duration: Motion.panel(600); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
    }
    ParallelAnimation {
        id: cartAnim
        NumberAnimation { target: clockFace; property: "rotation"; from: 0; to: 360; duration: Motion.panel(1000); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
        SequentialAnimation {
            NumberAnimation { target: cwShift; property: "y"; to: -46; duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: cwShift; property: "y"; to: 0; duration: Motion.panel(520); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
        }
        SequentialAnimation {
            NumberAnimation { target: cwShift; property: "x"; to: 60; duration: Motion.panel(500); easing.type: Easing.InOutSine }
            NumberAnimation { target: cwShift; property: "x"; to: 0; duration: Motion.panel(440); easing.type: Easing.InOutSine }
        }
    }
    Timer { id: relReset; interval: 1200; onTriggered: root.relTaps = 0 }
    Timer { id: titleReset; interval: 1400; onTriggered: root.titleTaps = 0 }
    Timer { id: bannerEdit; interval: 380; onTriggered: { root.bannerTaps = 0; root.beginEdit() } }

    // ---- data ------------------------------------------------------------------------
    ListModel {
        id: todoModel
        ListElement { task: "Study"; status: "To do" }
        ListElement { task: "Update system"; status: "In progress" }
        ListElement { task: "Organise files"; status: "Completed" }
    }

    ScriptModel {
        id: wsModel
        values: root.wsSlots
        objectProp: "id"
    }

    ScriptModel {
        id: periodModel
        values: root.screenTimePeriodRows[root.screenTimePeriod] || []
        objectProp: "id"
    }

    FileView {
        id: tasksFile
        path: Quickshell.dataDir + "/clockdrawer-tasks.json"
        onLoaded: root.loadTasks()
        onLoadFailed: error => console.warn("Could not load saved clock tasks:", error)
    }

    FileView {
        id: remindersFile
        path: Quickshell.dataDir + "/clockdrawer-reminders.json"
        onLoaded: root.loadReminders()
    }

    // Reminders ring even while the drawer is closed.
    Timer {
        interval: 1000
        running: root.reminders.some(function(r) { return !r.fired })
        repeat: true
        onTriggered: root.checkReminders()
    }

    FileView {
        id: profileFile
        path: Quickshell.dataDir + "/clockdrawer-profile.json"
        onLoaded: root.loadProfile()
    }

    Timer {
        id: closeTimer
        interval: 260
        onTriggered: root.windowVisible = false
    }

    Timer {
        interval: 1000
        running: root.opened
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = new Date()
            if (root.opened && !metadata.running) metadata.running = true
            if (root.opened && !playback.running) playback.running = true
        }
    }

    Process {
        id: metadata
        command: ["playerctl", "metadata", "--format", "{{title}}|{{artist}}|{{mpris:artUrl}}|{{mpris:length}}"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = this.text.trim().split("|")
                const newTitle = fields[0] || "Nothing playing"
                const durationMicroseconds = Number(fields[3] || 0)

                if (newTitle !== root.trackTitle)
                    root.trackPosition = 0

                root.trackTitle = newTitle
                root.trackArtist = fields[1] || "Open your music player"
                root.artUrl = fields[2] || ""
                root.trackDuration = Number.isFinite(durationMicroseconds)
                    ? durationMicroseconds / 1000000
                    : 0

                const lyricsKey = root.trackTitle + "|" + root.trackArtist
                if (lyricsKey !== root.lyricsKey) {
                    root.lyricsKey = lyricsKey
                    root.fetchLyrics()
                }
            }
        }
    }

    Process {
        id: playback
        command: ["playerctl", "status"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.playbackStatus = this.text.trim() || "Stopped"
        }
    }

    Process { id: playPause; command: ["playerctl", "play-pause"] }
    Process { id: previousTrack; command: ["playerctl", "previous"] }
    Process { id: nextTrack; command: ["playerctl", "next"] }
    Process { id: shuffleSet; running: false }
    Process { id: loopSet; running: false }
    Process {
        id: shuffleQuery
        command: ["playerctl", "shuffle"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.shuffleOn = this.text.trim() === "On"
        }
    }
    Process {
        id: loopQuery
        command: ["playerctl", "loop"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const v = this.text.trim()
                if (v === "None" || v === "Track" || v === "Playlist") root.loopMode = v
            }
        }
    }
    Timer {
        interval: 2500
        running: root.playerVisible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!shuffleQuery.running) shuffleQuery.running = true
            if (!loopQuery.running) loopQuery.running = true
        }
    }

    Process {
        id: positionQuery
        command: ["playerctl", "position"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const position = Number(this.text.trim())
                if (!Number.isFinite(position) || root.seekInProgress)
                    return
                if (Date.now() - root.lastSeekAt < 700)
                    return
                // Only snap when the local clock has drifted, otherwise keep it perfectly smooth.
                if (Math.abs(position - root.trackPosition) > 0.25 || root.playbackStatus !== "Playing")
                    root.trackPosition = position
            }
        }
    }

    Process {
        id: seekCommand
        command: ["playerctl", "position", "0"]
        running: false
    }

    Timer {
        interval: 1000
        running: root.playerVisible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!root.seekInProgress && !positionQuery.running)
                positionQuery.running = true
        }
    }

    Process {
        id: cava
        command: ["cava", "-p", Quickshell.shellDir + "/cava.conf"]
        running: root.opened && root.page === 1
        stdout: SplitParser {
            onRead: data => {
                const values = data.trim()
                    .split(";")
                    .filter(value => value.trim().length > 0)

                root.cavaTarget = values.map(value =>
                    Math.max(0, Math.min(8, Number(value) || 0))
                )
            }
        }
    }

    ScriptModel {
        id: deviceModel
        values: root.connectedDevices
        objectProp: "key"
    }

    // Bluetooth + wired audio devices. Only runs while the Profile tab is visible.
    Process {
        id: devicesProc
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/devices.py"]
        running: root.opened && root.page === 4
        stdout: SplitParser {
            onRead: data => {
                try {
                    const parsed = JSON.parse(data.trim())
                    root.connectedDevices = Array.isArray(parsed.devices) ? parsed.devices : []
                } catch (error) {
                    console.warn("Device list could not be read:", error)
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("devices.py:", this.text.trim())
        }
    }

    // Volume / brightness / eye-protection backends
    Process {
        id: volumeQuery
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const match = this.text.match(/([0-9]*\.?[0-9]+)/)
                if (match) root.volume = Math.max(0, Math.min(1, Number(match[1])))
                root.muted = this.text.indexOf("MUTED") !== -1
            }
        }
    }

    Process {
        id: brightQuery
        command: ["brightnessctl", "-m"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = this.text.trim().split(",")
                if (fields.length >= 5) {
                    root.brightnessAvailable = true
                    root.brightness = (parseInt(fields[3]) || 0) / 100
                } else {
                    root.brightnessAvailable = false
                }
            }
        }
    }

    Process {
        id: eyeFilter
        command: ["hyprsunset", "-t", "4000"]
        running: false
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("hyprsunset:", this.text.trim())
        }
    }

    Timer {
        id: eyeStartTimer
        interval: 150
        onTriggered: {
            if (!root.eyeProtection) return
            eyeFilter.command = ["hyprsunset", "-t", String(root.eyeTemps[root.eyeLevel])]
            eyeFilter.running = true
        }
    }

    Timer {
        interval: 2500
        running: root.opened && root.page === 4
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!volumeQuery.running) volumeQuery.running = true
            if (!brightQuery.running) brightQuery.running = true
            if (!quickQuery.running) quickQuery.running = true
        }
    }

    // CPU / RAM / storage / uptime etc. Only runs while the Profile tab is visible.
    Process {
        id: sysInfo
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/sysinfo.py"]
        running: root.opened && root.page === 4
        stdout: SplitParser {
            onRead: data => {
                try {
                    const s = JSON.parse(data.trim())
                    root.sysCpu = Number(s.cpu) || 0
                    root.sysMemUsed = Number(s.mem_used) || 0
                    root.sysMemTotal = Number(s.mem_total) || 1
                    root.sysDiskUsed = Number(s.disk_used) || 0
                    root.sysDiskTotal = Number(s.disk_total) || 1
                    root.sysUptime = Number(s.uptime) || 0
                    root.sysLoad = Number(s.load) || 0
                    root.sysGpu = (s.gpu_usage === null || s.gpu_usage === undefined) ? -1 : Number(s.gpu_usage)
                    root.sysGpuName = s.gpu_name || ""
                    root.sysNetRx = (s.net_rx_bps === null || s.net_rx_bps === undefined) ? -1 : Number(s.net_rx_bps)
                    root.sysNetTx = (s.net_tx_bps === null || s.net_tx_bps === undefined) ? -1 : Number(s.net_tx_bps)
                    root.sysNetIface = s.net_iface || ""
                    root.sysSwapUsed = Number(s.swap_used) || 0
                    root.sysSwapTotal = Number(s.swap_total) || 0
                    root.cpuHist = root.pushHist(root.cpuHist, root.sysCpu / 100)
                    root.memHist = root.pushHist(root.memHist, root.sysMemUsed / Math.max(1, root.sysMemTotal))
                    root.tempHist = root.pushHist(root.tempHist, (s.temp === null || s.temp === undefined ? 0 : Number(s.temp)) / 100)
                    root.diskHist = root.pushHist(root.diskHist, root.sysDiskUsed / Math.max(1, root.sysDiskTotal))
                    root.sysTemp = s.temp === null || s.temp === undefined ? -1 : Number(s.temp)
                    root.sysBattery = s.battery === null || s.battery === undefined ? -1 : Number(s.battery)
                    root.sysCharging = !!s.charging
                    root.sysHost = s.host || ""
                    root.sysKernel = s.kernel || ""
                } catch (error) {
                    console.warn("System info update could not be read:", error)
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("sysinfo.py:", this.text.trim())
        }
    }

    // Tracks daily display-awake time using Hyprland DPMS state.
    Process {
        id: screenTimeTracker
        onExited: {
            if (root.clearPending) clearScreenTimeData.running = true
        }
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/screen-time.py"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                try {
                    const state = JSON.parse(data.trim())
                    root.screenTimeToday = state.formatted || "Unavailable"
                    if (Array.isArray(state.hours)) root.screenTimeHours = state.hours
                    if (Array.isArray(state.half_hours)) root.screenTimeHalfHours = state.half_hours
                    if (Number.isFinite(Number(state.total_seconds))) root.screenTimeTotalSeconds = Number(state.total_seconds)
                    if (Number.isFinite(Number(state.average_seconds))) root.screenTimeAverageSeconds = Number(state.average_seconds)
                    if (Array.isArray(state.app_rows)) root.screenTimeApps = state.app_rows
                    if (state.period_rows && typeof state.period_rows === "object") root.screenTimePeriodRows = state.period_rows
                    else root.screenTimeTotalSeconds = root.screenTimeHours.reduce((sum, value) => sum + Number(value || 0), 0)
                } catch (error) {
                    console.warn("Screen-time update could not be read:", error)
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("Screen-time tracker:", this.text.trim())
        }
    }

    Process {
        id: clearScreenTimeData
        onExited: {
            root.clearPending = false
            screenTimeTracker.running = true
        }
        command: ["python3", Quickshell.shellDir + "/scripts/screen-time.py", "--clear"]
        running: false
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("Could not clear Screen Time data:", this.text.trim())
        }
    }

    // ---- lyrics --------------------------------------------------------------------------
    // Debounced, and waits for any previous lookup to be gone before starting the next one.
    Timer {
        id: lyricsTimer
        interval: 350
        onTriggered: {
            if (lyricsProc.running) {
                lyricsProc.running = false
                lyricsTimer.restart()
                return
            }
            if (root.lyricsStatus !== "loading") return
            lyricsProc.command = [
                "python3", Quickshell.shellDir + "/scripts/lyrics.py",
                root.trackTitle,
                root.trackArtist === "Open your music player" ? "" : root.trackArtist,
                String(Math.round(root.trackDuration))
            ]
            lyricsProc.running = true
        }
    }

    Process {
        id: lyricsProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (lyricsProc.running) return
                const raw = this.text.trim()
                if (!raw.length) return
                try {
                    const result = JSON.parse(raw)
                    if (result.title !== root.lyricsFor) return
                    root.lyricsLines = Array.isArray(result.lines) ? result.lines : []
                    root.lyricsPlain = result.plain || ""
                    root.lyricsStatus = result.status === "error" ? "none" : (result.status || "none")
                } catch (error) {
                    root.lyricsStatus = "none"
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length) console.warn("lyrics.py:", this.text.trim())
        }
    }

    // ---- timer ---------------------------------------------------------------------------
    Timer {
        interval: 100
        running: root.timerRunning
        repeat: true
        onTriggered: root.tickTimer()
    }

    // ---- quick settings state ------------------------------------------------------------
    Process {
        id: quickQuery
        command: ["sh", "-c",
            'echo "wifi=$(nmcli radio wifi 2>/dev/null)"; '
            + 'echo "bt=$(bluetoothctl show 2>/dev/null | grep -c "Powered: yes")"; '
            + 'echo "rfall=$(rfkill list 2>/dev/null | grep -c "Soft blocked")"; '
            + 'echo "rfok=$(rfkill list 2>/dev/null | grep -c "Soft blocked: no")"; '
            + 'echo "mic=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | grep -c MUTED)"; '
            + 'echo "pp=$(powerprofilesctl get 2>/dev/null)"']
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const v = {}
                this.text.split("\n").forEach(line => {
                    const i = line.indexOf("=")
                    if (i > 0) v[line.slice(0, i)] = line.slice(i + 1).trim()
                })
                if (v.wifi !== undefined) root.quickWifi = v.wifi === "enabled"
                if (v.bt !== undefined) root.quickBluetooth = Number(v.bt) > 0
                if (v.rfall !== undefined) root.quickAirplane = Number(v.rfall) > 0 && Number(v.rfok) === 0
                if (v.mic !== undefined) root.quickMicOn = Number(v.mic) === 0
                if (v.pp !== undefined) root.quickPowerSaver = v.pp === "power-saver"
            }
        }
    }

    Timer {
        id: quickRefreshTimer
        interval: 700
        onTriggered: if (!quickQuery.running) quickQuery.running = true
    }

    // Workspace/window data is polled only while the overview tab is visible.
    Process {
        id: workspaceQuery
        command: ["hyprctl", "-j", "workspaces"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (this.text === root.wsRawWs) return
                    root.wsRawWs = this.text
                    const data = JSON.parse(this.text)
                    root.workspaceList = data.filter(w => Number(w.id) > 0).sort((a, b) => Number(a.id) - Number(b.id))
                } catch (error) {
                    console.warn("clockdrawer workspaces:", error)
                }
            }
        }
    }

    Process {
        id: windowQuery
        command: ["hyprctl", "-j", "clients"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (this.text === root.wsRawWin) return
                    root.wsRawWin = this.text
                    const data = JSON.parse(this.text)
                    root.windowList = data.filter(w => w.workspace && Number(w.workspace.id) > 0)
                } catch (error) {
                    console.warn("clockdrawer clients:", error)
                }
            }
        }
    }

    Process {
        id: activeWorkspaceQuery
        command: ["hyprctl", "-j", "activeworkspace"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    root.activeWorkspaceId = Number(data.id)
                } catch (error) {
                    console.warn("clockdrawer active workspace:", error)
                }
            }
        }
    }

    Process { id: workspaceAction; running: false }
    Process { id: windowAction; running: false }

    Timer {
        id: workspaceRefreshTimer
        interval: 800
        repeat: true
        running: root.opened && root.page === 6
        triggeredOnStart: true
        onTriggered: root.refreshWorkspaces()
    }

    IpcHandler {
        target: "clockdrawer"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
        function page(number: int): void { root.page = Math.max(0, Math.min(6, number)) }
        function toggleTimer(): void { root.clockMode = "timer"; root.page = 2; root.open(); root.toggleTimer() }
    }

    PanelWindow {
        id: panel
        screen: ShellState.focusedScreen

        // Fullscreen + input mask: the drawer can morph to/from anywhere on screen,
        // while clicks outside it still reach the windows below.
        anchors { top: true; bottom: true; left: true; right: true }
        mask: Region { item: root.opened ? popupSlot : null }
        visible: root.opened || morph.t > 0
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:clockdrawer"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Untransformed copy of the drawer's rect (it changes size per page).
        Item {
            id: popupSlot
            x: popup.x
            y: popup.y
            width: popup.width
            height: popup.height
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "clockdrawer"
            slideFrom: root.barPosition
            fromBar: true
            shown: root.opened
            originItem: popupSlot
            screenName: panel.screen ? panel.screen.name : ""
            // Plain open: grows out of the bar's edge.
            openPivot: Qt.point(0.5, root.barAtBottom ? 1 : 0)
            openScaleX: 0.82
            openScaleY: 0.4
            openY: root.barAtBottom ? 26 : -26
            openDuration: Motion.panelOpenMs
            closeDuration: Motion.panelCloseMs

        Item {
            id: overlay
            anchors.fill: parent
            focus: root.opened

            // Page navigation must not steal keys while a text field is being edited.
            function typing() { return root.profileEditing || taskInput.activeFocus || reminderInput.activeFocus }
            function navigate(delta, event) {
                if (typing()) { event.accepted = false; return }
                root.page = (root.page + delta + 7) % 7
                event.accepted = true
            }

            Keys.onEscapePressed: {
                if (root.confirmClear) root.confirmClear = false
                else if (root.grabAddr !== "") root.grabAddr = ""
                else if (root.profileEditing) root.cancelEdit()
                else root.close()
            }
            Keys.onLeftPressed: function(event) { overlay.navigate(6, event) }
            Keys.onRightPressed: function(event) { overlay.navigate(1, event) }
            Keys.onTabPressed: function(event) { overlay.navigate(1, event) }
            Keys.onBacktabPressed: function(event) { overlay.navigate(6, event) }
            Keys.onPressed: function(event) {
                if (overlay.typing()) return
                if (event.text && event.text.length === 1 && /[a-z]/i.test(event.text))
                    root.eggKey(event.text.toLowerCase())
                if (root.grabAddr !== "" && root.page === 6 && event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
                    root.moveGrabbed(event.key === Qt.Key_0 ? 10 : event.key - Qt.Key_0)
                    event.accepted = true
                } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_7) {
                    root.page = event.key - Qt.Key_1
                    event.accepted = true
                } else if (event.key === Qt.Key_Space) {
                    if (root.page === 2 && root.clockMode === "timer") {
                        root.toggleTimer()
                    } else if (root.page === 1 || root.page === 4) {
                        playPause.running = true
                        root.playbackStatus = root.playbackStatus === "Playing" ? "Paused" : "Playing"
                    } else {
                        return
                    }
                    event.accepted = true
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }

            // surface of the drawer: flows out of the screen edge with the same S curve as the bar
            DockShape {
                visible: BarSettings.slide
                z: 0
                edge: root.barPosition
                x: popup.x - shoulder
                y: popup.y
                bodyWidth: popup.width
                bodyHeight: popup.height
                shoulder: 22
                radius: Theme.r(28)
                color: Theme.alpha(Colors.bg, BarSettings.panelAlpha)
                layer.enabled: BarSettings.shadows && BarSettings.slide
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: Surface.shadowOpacity
                    shadowBlur: BarSettings.shadowSize
                    shadowVerticalOffset: root.barAtBottom ? -BarSettings.shadowLength : BarSettings.shadowLength
                    autoPaddingEnabled: true
                }
            }

            G2Rect {
                id: popup
                z: 1
                // Workspaces keeps its compact overview strip, now with the shared header so
                // the navigation selectors stay available there; every other section is full size.
                width: root.page === 6
                    ? Math.min(780, overlay.width - 40)
                    : Math.min(1040, overlay.width - 48)
                height: root.page === 6
                    ? Math.min(340, overlay.height - 24)
                    : Math.min(590, overlay.height - 20)
                Behavior on width { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                Behavior on height { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.barAtBottom ? overlay.height - root.barEdgeOffset - popup.height : root.barEdgeOffset
                radius: Theme.r(28)
                Behavior on radius { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                color: BarSettings.slide ? "transparent" : Theme.alpha(Colors.bg, BarSettings.panelAlpha)
                clip: true
                layer.enabled: BarSettings.shadows && !BarSettings.slide
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: Surface.shadowOpacity
                    shadowBlur: BarSettings.shadowSize
                    shadowVerticalOffset: BarSettings.shadowLength
                    autoPaddingEnabled: true
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {}
                }


                // the line that gets drawn across the top whenever the page changes
                G2Rect {
                    z: 60
                    x: 34
                    y: 8
                    height: 2
                    radius: Theme.r(1)
                    width: (popup.width - 68) * root.pageSweep
                    color: Colors.wallAccent
                    opacity: root.pageSweep < 1 ? (1 - root.pageSweep * root.pageSweep) * 0.85 : 0
                    G2Rect {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        width: 8
                        height: 8
                        radius: Theme.r(4)
                        color: Colors.wallAccent
                    }
                }

                Item {
                    z: 72
                    anchors.fill: parent
                    visible: root.sparkT > 0 && root.sparkT < 1
                    Repeater {
                        model: 10
                        delegate: Text {
                            required property int index
                            readonly property real ang: index * Math.PI / 5
                            readonly property real r: 14 + 46 * root.sparkT * (0.75 + (index % 3) * 0.15)
                            x: root.sparkX + Math.cos(ang) * r - width / 2
                            y: root.sparkY + Math.sin(ang) * r - height / 2
                            text: "✦"
                            color: index % 2 ? Colors.fg : Colors.wallAccent
                            font.pixelSize: 12 + (index % 3) * 3
                            opacity: 1 - root.sparkT
                            scale: 1 - 0.5 * root.sparkT
                            rotation: root.sparkT * 120
                        }
                    }
                }

                // ---- effect layers (confetti, rain, plane, toast) ----
                Item {
                    id: confettiLayer
                    z: 70
                    anchors.fill: parent
                    visible: root.confettiT > 0 && root.confettiT < 1
                    Repeater {
                        model: 40
                        delegate: G2Rect {
                            required property int index
                            readonly property real ang: index * 2.39996
                            readonly property real spd: 140 + (index * 53) % 170
                            readonly property real t: root.confettiT
                            x: confettiLayer.width / 2 + Math.cos(ang) * spd * t * 1.5
                            y: confettiLayer.height * 0.42 + Math.sin(ang) * spd * t * 0.9 + 420 * t * t - 120 * t
                            width: 6 + (index % 3) * 2
                            height: 10
                            radius: Theme.r(2)
                            rotation: index * 47 + t * 540 * (index % 2 ? 1 : -1)
                            opacity: t < 0.75 ? 1 : (1 - t) / 0.25
                            color: root.confettiRainbow ? Qt.hsla((index * 0.071) % 1, 0.8, 0.62, 1)
                                : (index % 4 === 0 ? Colors.fg : Colors.wallAccent)
                        }
                    }
                }

                Item {
                    id: rainLayer
                    z: 65
                    anchors.fill: parent
                    visible: root.rainT > 0 && root.rainT < 1
                    Repeater {
                        model: 30
                        delegate: Text {
                            required property int index
                            x: index * (rainLayer.width / 30) + 4
                            y: -170 + (rainLayer.height + 340) * Math.min(1, Math.max(0, root.rainT * 1.25 - (index % 7) * 0.04)) * (0.8 + (index % 4) * 0.08)
                            text: root.rainString(index)
                            color: Colors.wallAccent
                            opacity: Math.sin(Math.PI * root.rainT) * 0.75
                            font.family: "monospace"
                            font.pixelSize: 13
                            lineHeight: 0.9
                        }
                    }
                }

                // plane launched from the airplane tile, with a short trail
                Item {
                    z: 66
                    anchors.fill: parent
                    visible: root.planeT > 0 && root.planeT < 1
                    Repeater {
                        model: 9
                        delegate: G2Rect {
                            required property int index
                            readonly property var pt: root.planePos(Math.max(0, root.planeT - (index + 1) * 0.018))
                            x: pt.x - width / 2
                            y: pt.y - height / 2
                            width: 5 - index * 0.4
                            height: width
                            radius: Theme.circle(width)
                            color: Colors.wallAccent
                            opacity: 0.5 * (1 - index / 9)
                        }
                    }
                    Text {
                        readonly property var p0: root.planePos(root.planeT)
                        readonly property var p1: root.planePos(root.planeT + 0.01)
                        x: p0.x - width / 2
                        y: p0.y - height / 2
                        text: "󰀝"
                        color: Colors.wallAccent
                        font.pixelSize: 22
                        rotation: Math.atan2(p1.y - p0.y, p1.x - p0.x) * 180 / Math.PI - root.planeNoseAngle
                        scale: 0.9 + 0.2 * Math.sin(Math.PI * root.planeT)
                    }
                }

                G2Rect {
                    id: eggToast
                    z: 80
                    visible: root.eggT > 0.01
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: popup.height - 62 + (1 - root.eggT) * 26
                    width: Math.min(eggLabel.implicitWidth + 36, popup.width - 80)
                    height: 32
                    radius: Theme.r(16)
                    color: Colors.wallAccent
                    opacity: Math.max(0, Math.min(1, root.eggT))
                    scale: 0.8 + 0.2 * Math.min(1, root.eggT)
                    Text {
                        id: eggLabel
                        anchors.centerIn: parent
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        text: root.eggText
                        color: Colors.bg
                        font.family: Appearance.font
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                G2Rect {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Colors.fill3
                    opacity: 0.06
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 13
                    opacity: Math.max(0, Math.min(1, (root.reveal - 0.3) / 0.7))
                    Behavior on anchors.margins { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                    // Shared header on every section: section title, the seven independent
                    // navigation selectors (one per section, in order), the running-timer pill
                    // and the close button, so navigation is always available and the active
                    // section is always marked.
                    Item {
                        width: parent.width
                        height: 30

                        // The header is icon-only: the section title text stays in the tree for
                        // the easter egg (five taps on the active selector) but is never shown,
                        // so the seven section icons are the only thing resting in the header.
                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            id: pageTitle
                            visible: false
                            text: {
                                const section = root.sections[root.page] || root.sections[0]
                                return root.jp ? section.jp : section.title
                            }
                            color: Colors.label2
                            font.family: Appearance.font
                            font.pixelSize: 11
                            font.letterSpacing: 1.5
                            opacity: root.headerReveal
                            transform: Translate { x: (1 - root.headerReveal) * -10 }
                            NumberAnimation { id: titleSpin; target: pageTitle; property: "rotation"; from: 0; to: 360; duration: Motion.panel(700); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                        }

                        // One independent selector per section, in section order. Every selector
                        // is icon-only at rest so the header stays quiet; hovering one expands it
                        // to reveal that section's label (Japanese when root.jp is on) and the
                        // active one keeps its accent tint, so the active section is always clear
                        // even with no text on screen. Clicking selects only that section; five
                        // taps on the already-active selector still play the title easter egg.
                        Row {
                            id: sectionNav
                            anchors.centerIn: parent
                            spacing: 4

                            Repeater {
                                model: root.sections
                                delegate: G2Rect {
                                    id: navTab
                                    required property var modelData
                                    required property int index
                                    readonly property bool on: root.page === index
                                    readonly property bool expanded: navArea.containsMouse
                                    width: navRow.implicitWidth + (expanded ? 22 : 16)
                                    height: 28
                                    radius: Theme.r(14)
                                    clip: true
                                    color: on ? Theme.alpha(Colors.wallAccent, 0.16)
                                         : expanded ? Theme.alpha(Colors.fg, 0.07)
                                         : "transparent"
                                    border.width: Preferences.bw(on ? 1 : 0)
                                    border.color: Theme.alpha(Colors.wallAccent, 0.5)
                                    scale: navArea.pressed ? 0.94 : 1
                                    Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on width { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                    Row {
                                        id: navRow
                                        anchors.centerIn: parent
                                        spacing: navTab.expanded ? 6 : 0

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: navTab.modelData.icon
                                            color: navTab.on ? Colors.wallAccent : (navTab.expanded ? Colors.fg : Colors.label2)
                                            font.family: Appearance.font
                                            font.pixelSize: 15
                                            Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: navTab.expanded
                                            text: root.jp ? navTab.modelData.jp : navTab.modelData.title
                                            color: navTab.on ? Colors.fg : Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 11
                                            font.bold: navTab.on
                                            font.letterSpacing: 0.8
                                            opacity: navTab.on ? 1 : 0.9
                                        }
                                    }

                                    MouseArea {
                                        id: navArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (navTab.on) root.titleTap()
                                            root.page = navTab.index
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            anchors.right: closeX.left
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: (root.timerRunning || root.timerFinished) && root.page !== 2 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            text: "󰔛  " + (root.timerFinished ? "Done" : root.timerText(root.timerRemaining))
                            color: Colors.wallAccent
                            font.family: Appearance.font
                            font.pixelSize: 11
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.clockMode = "timer"; root.page = 2 }
                            }
                        }

                        Text {
                            id: closeX
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "×"
                            color: closeArea.containsMouse ? Colors.fg : Colors.label2
                            font.pixelSize: 24
                            rotation: closeArea.containsMouse ? 90 : 0
                            scale: closeArea.pressed ? 0.8 : 1
                            Behavior on rotation { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                anchors.margins: -8
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        // header (30) + spacing (13) on every section
                        height: parent.height - 43

                        // CALENDAR TAB
                        Page {
                            index: 0
                            currentPage: root.page

                            Row {
                                anchors.fill: parent
                                spacing: 24

                                Column {
                                    width: parent.width * 0.46
                                    height: parent.height
                                    spacing: 14

                                    Item {
                                        id: calHeader
                                        width: parent.width
                                        height: 35

                                        Row {
                                            width: parent.width
                                            height: 35

                                            IconButton {
                                                glyph: "‹"
                                                size: 28
                                                tint: Colors.wallAccent
                                                onClicked: root.changeMonth(-1)
                                            }
                                            Item { width: 20; height: 1 }
                                            Text {
                                                text: root.monthYear(root.shownMonth)
                                                color: Colors.fg
                                                font.family: Appearance.font
                                                font.pixelSize: 17
                                                verticalAlignment: Text.AlignVCenter
                                                opacity: root.calOpacity
                                                transform: Translate { x: root.calShift }
                                            }
                                            Item { width: 20; height: 1 }
                                            IconButton {
                                                glyph: "›"
                                                size: 28
                                                tint: Colors.wallAccent
                                                onClicked: root.changeMonth(1)
                                            }
                                        }

                                        // jump back to today whenever you wander off
                                        G2Rect {
                                            id: todayPill
                                            readonly property bool away: !(root.sameDay(root.selectedDate, root.now)
                                                && root.shownMonth.getMonth() === root.now.getMonth()
                                                && root.shownMonth.getFullYear() === root.now.getFullYear())
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 64
                                            height: 26
                                            radius: Theme.r(12)
                                            color: todayArea.containsMouse ? Colors.wallAccent : Colors.fill2
                                            opacity: away ? 1 : 0
                                            enabled: away
                                            scale: (away ? 1 : 0.6) * (todayArea.pressed ? 0.9 : 1)
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on scale { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.tr("Today", "今日")
                                                color: todayArea.containsMouse ? Colors.bg : Colors.wallAccent
                                                font.family: Appearance.font
                                                font.pixelSize: 12
                                            }
                                            MouseArea {
                                                id: todayArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.goToday()
                                            }
                                        }
                                    }

                                    Grid {
                                        columns: 7
                                        spacing: 7
                                        Repeater {
                                            model: root.jp ? ["月", "火", "水", "木", "金", "土", "日"] : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                                            Text {
                                                required property string modelData
                                                width: 44
                                                height: 24
                                                text: modelData
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                                horizontalAlignment: Text.AlignHCenter
                                            }
                                        }
                                    }

                                    Item {
                                        id: calGridHost
                                        width: 7 * 44 + 6 * 7
                                        height: 6 * 40 + 5 * 7
                                        opacity: root.calOpacity
                                        transform: Translate { x: root.calShift }

                                        readonly property int selIndex: Math.round((root.dayStart(root.selectedDate).getTime() - root.dayStart(root.cellDate(0)).getTime()) / 86400000)
                                        readonly property bool selVisible: selIndex >= 0 && selIndex < 42

                                        // the selection pill glides (and overshoots a little) from day to day
                                        G2Rect {
                                            id: calSelPill
                                            width: 44
                                            height: 40
                                            radius: Theme.r(12)
                                            color: Colors.wallAccent
                                            x: (Math.max(0, calGridHost.selIndex) % 7) * 51
                                            y: Math.floor(Math.max(0, calGridHost.selIndex) / 7) * 47
                                            opacity: calGridHost.selVisible ? Math.min(1, root.calWave * 2) : 0
                                            // real spring physics: it accelerates toward the new day, overshoots, wobbles, settles
                                            Behavior on x { enabled: !monthSwap.running; NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on y { enabled: !monthSwap.running; NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }

                                        Grid {
                                            columns: 7
                                            spacing: 7

                                            Repeater {
                                                model: 42
                                                delegate: G2Rect {
                                                    id: dayCell
                                                    required property int index
                                                    readonly property int cellCol: index % 7
                                                    readonly property int cellRow: Math.floor(index / 7)
                                                    property var cellDay: root.cellDate(index)
                                                    property int day: cellDay.getDate()
                                                    property bool inMonth: root.validDay(index)
                                                    property bool selected: root.sameDay(cellDay, root.selectedDate)
                                                    property bool today: root.sameDay(cellDay, root.now)
                                                    property int remCount: root.reminderCount(cellDay)
                                                    property bool remPending: root.pendingCount(cellDay) > 0
                                                    property real wave: Math.max(0, Math.min(1, root.calWave * 2.2 - (cellCol + cellRow) * 0.1))
                                                    property real pulse: 0
                                                    width: 44
                                                    height: 40
                                                    radius: Theme.r(12)
                                                    opacity: wave
                                                    color: !selected && dayArea.containsMouse ? Colors.fill2
                                                        : (!selected && today ? Colors.surface2 : "transparent")
                                                    scale: dayArea.pressed ? 0.86 : (selected ? 1.05 : (dayArea.containsMouse ? 1.08 : 1))
                                                    transform: Translate { y: (1 - dayCell.wave) * 12 - (dayArea.containsMouse && !dayCell.selected ? 2 : 0)
                                                        Behavior on y { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } } }

                                                    Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                    // today breathes
                                                    G2Rect {
                                                        anchors.fill: parent
                                                        radius: parent.radius
                                                        color: "transparent"
                                                        border.width: Preferences.bw(1.5)
                                                        border.color: Colors.wallAccent
                                                        visible: dayCell.today && !dayCell.selected
                                                        opacity: 0.35 + 0.65 * dayCell.pulse
                                                    }
                                                    SequentialAnimation {
                                                        running: dayCell.today && !dayCell.selected && root.opened && root.page === 0
                                                        loops: Animation.Infinite
                                                        NumberAnimation { target: dayCell; property: "pulse"; to: 1; duration: Motion.panel(1200); easing.type: Easing.InOutSine }
                                                        NumberAnimation { target: dayCell; property: "pulse"; to: 0; duration: Motion.panel(1200); easing.type: Easing.InOutSine }
                                                    }

                                                    Text {
                                                        anchors.centerIn: parent
                                                        anchors.verticalCenterOffset: dayCell.remCount > 0 ? -4 : 0
                                                        text: dayCell.day
                                                        color: dayCell.selected ? Colors.bg : (dayCell.cellCol >= 5 ? Colors.wallAccent : Colors.fg)
                                                        opacity: dayCell.inMonth ? 1 : 0.38
                                                        font.family: Appearance.font
                                                        font.pixelSize: 13
                                                        font.bold: dayCell.today || dayCell.selected
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }

                                                    // one dot per reminder (up to three)
                                                    Row {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottom: parent.bottom
                                                        anchors.bottomMargin: 5
                                                        spacing: 3
                                                        Repeater {
                                                            model: Math.min(3, dayCell.remCount)
                                                            delegate: G2Rect {
                                                                width: 4
                                                                height: 4
                                                                radius: Theme.r(2)
                                                                color: dayCell.selected ? Colors.bg : (dayCell.remPending ? Colors.wallAccent : Colors.label2)
                                                                NumberAnimation on scale { from: 0; to: 1; duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                            }
                                                        }
                                                    }

                                                    Sparkle {
                                                        id: daySpark
                                                        anchors.centerIn: parent
                                                    }

                                                    MouseArea {
                                                        id: dayArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            root.selectDate(dayCell.cellDay)
                                                            daySpark.fire()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // what is coming up across all dates
                                    G2Rect {
                                        id: nextUp
                                        width: parent.width
                                        height: nextCol.implicitHeight + 24
                                        radius: Theme.r(16)
                                        color: Colors.fill2
                                        Behavior on height { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                        Column {
                                            id: nextCol
                                            x: 14
                                            y: 12
                                            width: parent.width - 28
                                            spacing: 6

                                            Item {
                                                width: parent.width
                                                height: 14
                                                Text {
                                                    text: "NEXT UP"
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    font.letterSpacing: 1.4
                                                }
                                                Text {
                                                    anchors.right: parent.right
                                                    text: "Week " + root.isoWeek(root.selectedDate) + "  ·  " + root.yearPercent(root.selectedDate) + "% of " + root.selectedDate.getFullYear()
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                }
                                            }
                                            G2Rect {
                                                width: parent.width
                                                height: 3
                                                radius: Theme.r(2)
                                                color: Colors.surface2
                                                G2Rect {
                                                    height: parent.height
                                                    radius: Theme.r(2)
                                                    color: Colors.wallAccent
                                                    width: parent.width * root.yearPercent(root.selectedDate) / 100
                                                    Behavior on width { NumberAnimation { duration: Motion.panel(600); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                }
                                            }
                                            Text {
                                                visible: root.upcoming(1).length === 0
                                                width: parent.width
                                                height: 22
                                                verticalAlignment: Text.AlignVCenter
                                                text: "Nothing scheduled yet. Pick a day and add one ✦"
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                            Repeater {
                                                model: ScriptModel {
                                                    values: root.upcoming(3)
                                                    objectProp: "rid"
                                                }
                                                delegate: Item {
                                                    id: nextRow
                                                    required property var modelData
                                                    required property int index
                                                    width: nextCol.width
                                                    height: 22
                                                    scale: nextArea.pressed ? 0.97 : 1
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    NumberAnimation on opacity { from: 0; to: 1; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

                                                    MiniClock {
                                                        id: nextFace
                                                        width: 18
                                                        height: 18
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        hour12: new Date(nextRow.modelData.when).getHours()
                                                        minute: new Date(nextRow.modelData.when).getMinutes()
                                                    }
                                                    Text {
                                                        id: nextWhen
                                                        x: 28
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: Qt.formatDate(new Date(nextRow.modelData.when), "ddd d") + " · " + root.timeText(nextRow.modelData.when)
                                                        color: nextArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    Text {
                                                        x: nextWhen.x + nextWhen.implicitWidth + 10
                                                        width: parent.width - x
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: nextRow.modelData.text
                                                        color: Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                    }
                                                    MouseArea {
                                                        id: nextArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            root.selectDate(new Date(nextRow.modelData.when))
                                                            root.calTab = 1
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    width: 1
                                    height: parent.height
                                    color: Colors.hairline
                                    opacity: 0.45
                                }

                                Column {
                                    width: parent.width * 0.46
                                    height: parent.height
                                    spacing: 11

                                    Item {
                                        width: parent.width
                                        height: 28

                                        Text {
                                            id: selectedLabel
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.dateShort(root.selectedDate)
                                            color: Colors.wallAccent
                                            font.family: Appearance.font
                                            font.pixelSize: 17
                                            onTextChanged: { labelPop.restart(); dayUnderline.play() }
                                            SequentialAnimation {
                                                id: labelPop
                                                NumberAnimation { target: selectedLabel; property: "opacity"; to: 0.25; duration: Motion.panel(70) }
                                                NumberAnimation { target: selectedLabel; property: "opacity"; to: 1; duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                            }
                                        }
                                        Squiggle {
                                            id: dayUnderline
                                            x: 0
                                            y: parent.height - 4
                                            width: selectedLabel.implicitWidth
                                            height: 8
                                            Component.onCompleted: play()
                                        }
                                        G2Rect {
                                            id: relPill
                                            readonly property bool isToday: root.sameDay(root.selectedDate, root.now)
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: relText.implicitWidth + 24
                                            height: 24
                                            radius: Theme.r(12)
                                            color: isToday ? Colors.wallAccent : Colors.fill2
                                            Behavior on width { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            scale: relArea.pressed ? 0.92 : 1
                                            Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            MouseArea {
                                                id: relArea
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.relTap()
                                            }
                                            Text {
                                                id: relText
                                                anchors.centerIn: parent
                                                text: root.dateEgg(root.selectedDate) || root.relativeDay(root.selectedDate)
                                                color: relPill.isToday ? Colors.bg : Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                            }
                                        }
                                    }

                                    // Tasks | Reminders
                                    G2Rect {
                                        id: calSwitch
                                        width: parent.width
                                        height: 36
                                        radius: Theme.r(16)
                                        color: Colors.fill2

                                        G2Rect {
                                            id: calThumb
                                            x: 4 + root.calTab * width
                                            y: 4
                                            width: (calSwitch.width - 8) / 2
                                            height: calSwitch.height - 8
                                            radius: Theme.r(12)
                                            color: Colors.wallAccent
                                            Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        Row {
                                            anchors.fill: parent
                                            anchors.margins: 4
                                            Repeater {
                                                model: 2
                                                delegate: Item {
                                                    id: switchTab
                                                    required property int index
                                                    width: (calSwitch.width - 8) / 2
                                                    height: parent.height
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: switchTab.index === 0
                                                            ? "Tasks  " + root.tasksTotal
                                                            : "Reminders  " + root.remindersOn(root.selectedDate).length
                                                        color: root.calTab === switchTab.index ? Colors.bg : Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 12
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.calTab = switchTab.index
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        id: calPanes
                                        width: parent.width
                                        height: parent.height - 28 - 36 - 22

                                        // ---- tasks (unchanged) ----
                                        Column {
                                            id: tasksPane
                                            width: parent.width
                                            height: parent.height
                                            spacing: 11
                                            opacity: root.calTab === 0 ? 1 : 0
                                            visible: opacity > 0.01
                                            enabled: root.calTab === 0
                                            transform: Translate {
                                                x: root.calTab === 0 ? 0 : -34
                                                Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            // one pill: + icon | text | status picker | add button
                                            G2Rect {
                                                id: taskBox
                                                width: parent.width
                                                height: 50
                                                radius: Theme.r(22)
                                                color: taskInput.activeFocus ? Colors.surface2 : Colors.fill2
                                                border.width: Preferences.bw(1)
                                                border.color: taskInput.activeFocus ? Colors.wallAccent : Colors.hairline
                                                Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                Behavior on border.color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                            Row {
                                                id: taskRow
                                                anchors.fill: parent
                                                anchors.leftMargin: 16
                                                anchors.rightMargin: 7
                                                spacing: 8
                                                Text {
                                                    id: taskPlus
                                                    text: "+"
                                                    color: Colors.wallAccent
                                                    font.pixelSize: 22
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    rotation: taskInput.activeFocus ? 90 : 0
                                                    Behavior on rotation { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                }
                                                TextField {
                                                    id: taskInput
                                                    width: taskRow.width - taskPlus.width - taskStatus.width - taskAddBtn.width - 24
                                                    height: parent.height
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    leftPadding: 2
                                                    rightPadding: 4
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    selectByMouse: true
                                                    placeholderText: "Add a task…"
                                                    color: Colors.fg
                                                    placeholderTextColor: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 15
                                                    background: Item {}
                                                    onAccepted: submitTask()
                                                    function submitTask() {
                                                        const value = text.trim()
                                                        if (/rm\s+-rf/i.test(value)) { root.eggFlash("permission denied"); text = ""; return }
                                                        if (value.length) {
                                                            const grass = value.toLowerCase() === "touch grass"
                                                            todoModel.append({"task": value, "status": grass ? "Completed" : root.statusFromGlyph(taskStatus.currentIndex)})
                                                            if (grass) root.eggFlash("already done, nice")
                                                            root.saveTasks()
                                                            text = ""
                                                        }
                                                    }
                                                }
                                                ComboBox {
                                                    id: taskStatus
                                                    width: 42
                                                    height: 36
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    model: ["○", "◐", "●"]
                                                    currentIndex: 0
                                                    font.family: Appearance.font
                                                    font.pixelSize: 18
                                                    contentItem: Text {
                                                        text: taskStatus.displayText
                                                        color: Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 19
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                    indicator: Item { width: 0; height: 0 }
                                                    background: G2Rect { radius: Theme.r(16); color: taskStatus.hovered ? Colors.fill2 : "transparent"; Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } } }
                                                    delegate: ItemDelegate {
                                                        width: taskStatus.popup.width - 12
                                                        height: 38
                                                        highlighted: taskStatus.highlightedIndex === index
                                                        contentItem: Text {
                                                            text: modelData
                                                            color: Colors.fg
                                                            font.family: Appearance.font
                                                            font.pixelSize: 20
                                                            horizontalAlignment: Text.AlignHCenter
                                                            verticalAlignment: Text.AlignVCenter
                                                        }
                                                        background: G2Rect {
                                                            radius: Theme.r(16)
                                                            color: parent.highlighted ? Colors.surface2 : "transparent"
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        }
                                                    }
                                                    popup: Popup {
                                                        x: (taskStatus.width - width) / 2
                                                        y: (taskStatus.height - height) / 2
                                                        width: 76
                                                        padding: 6
                                                        implicitHeight: contentItem.implicitHeight + padding * 2
                                                        enter: Transition {
                                                            ParallelAnimation {
                                                                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                                NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                            }
                                                        }
                                                        exit: Transition {
                                                            NumberAnimation { property: "opacity"; to: 0; duration: Motion.panel(100); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                        }
                                                        background: G2Rect {
                                                            radius: Theme.r(16)
                                                            color: Colors.fill2
                                                            border.width: Preferences.bw(0)
                                                        }
                                                        contentItem: ListView {
                                                            clip: true
                                                            implicitHeight: contentHeight
                                                            model: taskStatus.popup.visible ? taskStatus.delegateModel : null
                                                            currentIndex: taskStatus.highlightedIndex
                                                            spacing: 2
                                                        }
                                                    }
                                                }
                                                G2Rect {
                                                    id: taskAddBtn
                                                    width: 38
                                                    height: 38
                                                    radius: Theme.r(16)
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    readonly property bool ready: taskInput.text.trim().length > 0
                                                    color: ready ? Colors.wallAccent : Colors.surface2
                                                    scale: taskAddArea.pressed ? 0.88 : (taskAddArea.containsMouse && ready ? 1.08 : 1)
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "↑"
                                                        color: taskAddBtn.ready ? Colors.bg : Colors.label2
                                                        font.family: Appearance.font
                                                        font.pixelSize: 18
                                                        font.bold: true
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    MouseArea {
                                                        id: taskAddArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: taskAddBtn.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                        onClicked: { taskInput.submitTask(); taskInput.forceActiveFocus() }
                                                    }
                                                }
                                            }
                                            }

                                            ListView {
                                                id: todoList
                                                width: parent.width
                                                height: Math.max(160, parent.height - 61 - 26)
                                                clip: true
                                                spacing: 9
                                                model: todoModel
                                                boundsBehavior: Flickable.StopAtBounds

                                                add: Transition {
                                                    ParallelAnimation {
                                                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                        NumberAnimation { property: "x"; from: -26; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                    }
                                                }
                                                remove: Transition {
                                                    ParallelAnimation {
                                                        NumberAnimation { property: "opacity"; to: 0; duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                        NumberAnimation { property: "x"; to: 34; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
                                                    }
                                                }
                                                displaced: Transition {
                                                    NumberAnimation { properties: "x,y"; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                }

                                                delegate: Item {
                                                    id: todoItem
                                                    required property string task
                                                    required property string status
                                                    required property int index
                                                    width: ListView.view.width
                                                    height: 36

                                                    Row {
                                                        anchors.fill: parent
                                                        spacing: 8

                                                        Text {
                                                            width: parent.width - 62
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: todoItem.task
                                                            color: todoItem.status === "Completed" ? Colors.label2 : Colors.fg
                                                            font.family: Appearance.font
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            font.strikeout: todoItem.status === "Completed"
                                                            opacity: todoItem.status === "Completed" ? 0.6 : 1
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        }
                                                        Text {
                                                            id: glyph
                                                            width: 24
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: root.statusGlyph(todoItem.status)
                                                            color: todoItem.status === "Completed" ? Colors.label2 : Colors.wallAccent
                                                            font.pixelSize: 20
                                                            horizontalAlignment: Text.AlignHCenter
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            onTextChanged: glyphPop.restart()
                                                            Sparkle {
                                                                id: taskSpark
                                                                anchors.centerIn: parent
                                                            }
                                                            SequentialAnimation {
                                                                id: glyphPop
                                                                NumberAnimation { target: glyph; property: "scale"; to: 1.4; duration: Motion.panel(90); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                                NumberAnimation { target: glyph; property: "scale"; to: 1; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                            }
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    const next = todoItem.status === "To do" ? "In progress" : todoItem.status === "In progress" ? "Completed" : "To do"
                                                                    todoModel.setProperty(todoItem.index, "status", next)
                                                                    root.saveTasks()
                                                                    if (next === "Completed") {
                                                                        taskSpark.fire()
                                                                        if (root.tasksTotal > 0 && root.tasksDone === root.tasksTotal) root.confetti(false)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                        Text {
                                                            id: removeX
                                                            text: "×"
                                                            color: removeArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                            font.pixelSize: 17
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            scale: removeArea.containsMouse ? 1.25 : 1
                                                            Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            MouseArea {
                                                                id: removeArea
                                                                anchors.fill: parent
                                                                anchors.margins: -5
                                                                hoverEnabled: true
                                                                onClicked: {
                                                                    todoModel.remove(todoItem.index)
                                                                    root.saveTasks()
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                        }

                                        // clear completed tasks
                                        Item {
                                            z: 5
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            width: clearDoneText.implicitWidth + 20
                                            height: 24
                                            opacity: root.calTab === 0 && root.tasksDone > 0 ? 1 : 0
                                            visible: opacity > 0.01
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Text {
                                                id: clearDoneText
                                                anchors.centerIn: parent
                                                text: "Clear " + root.tasksDone + " done"
                                                color: clearDoneArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                                Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }
                                            MouseArea {
                                                id: clearDoneArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.clearCompletedTasks()
                                            }
                                        }

                                        // ---- reminders ----
                                        Item {
                                            id: remPane
                                            property bool justAdded: false
                                            width: parent.width
                                            height: parent.height
                                            opacity: root.calTab === 1 ? 1 : 0
                                            visible: opacity > 0.01
                                            enabled: root.calTab === 1
                                            transform: Translate {
                                                x: root.calTab === 1 ? 0 : 34
                                                Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                            function submit() {
                                                if (!root.remValid) {
                                                    addShake.restart()
                                                    return
                                                }
                                                if (root.addReminder(reminderInput.text)) {
                                                    reminderInput.text = ""
                                                    justAdded = true
                                                    addedReset.restart()
                                                }
                                            }

                                            Timer { id: addedReset; interval: 1100; onTriggered: remPane.justAdded = false }

                                            Column {
                                                id: remCol
                                                width: parent.width
                                                spacing: 10

                                                TextField {
                                                    id: reminderInput
                                                    width: parent.width
                                                    height: 42
                                                    leftPadding: 18
                                                    placeholderText: "Remind me to …"
                                                    color: Colors.fg
                                                    placeholderTextColor: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 15
                                                    background: G2Rect {
                                                        radius: Theme.r(22)
                                                        color: Colors.fill2
                                                        border.width: Preferences.bw(reminderInput.activeFocus ? 1 : 0)
                                                        border.color: Colors.wallAccent
                                                        Behavior on border.width { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    onAccepted: remPane.submit()
                                                }

                                                Row {
                                                    width: parent.width
                                                    height: 56
                                                    spacing: 10

                                                    // one button spawns the analog clock
                                                    G2Rect {
                                                        id: timeBtn
                                                        width: parent.width - addBtn.width - 10
                                                        height: 56
                                                        radius: Theme.r(16)
                                                        color: (timeArea.containsMouse || remPicker.shown) ? Colors.surface2 : Colors.fill2
                                                        border.width: Preferences.bw(remPicker.shown ? 1 : 0)
                                                        border.color: Colors.wallAccent
                                                        scale: timeArea.pressed ? 0.96 : 1
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                        Row {
                                                            x: 12
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            spacing: 10
                                                            MiniClock {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                width: 36
                                                                height: 36
                                                                hour12: root.remHour
                                                                minute: root.remMin
                                                            }
                                                            RollText {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: root.remHour + ":" + root.pad2(root.remMin)
                                                                size: 24
                                                                family: Appearance.font
                                                            }
                                                            RollText {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: root.remPM ? "PM" : "AM"
                                                                size: 14
                                                                family: Appearance.font
                                                                tint: Colors.wallAccent
                                                            }
                                                        }
                                                        Text {
                                                            anchors.right: parent.right
                                                            anchors.rightMargin: 12
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: "set time ›"
                                                            color: Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 11
                                                        }
                                                        MouseArea {
                                                            id: timeArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: remPicker.shown = true
                                                        }
                                                    }

                                                    G2Rect {
                                                        id: addBtn
                                                        width: 124
                                                        height: 56
                                                        radius: Theme.r(16)
                                                        color: root.remValid ? Colors.wallAccent : Colors.fill2
                                                        scale: addArea.pressed ? 0.93 : (addArea.containsMouse ? 1.04 : 1)
                                                        transform: Translate { id: addShift }
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                        SequentialAnimation {
                                                            id: addShake
                                                            NumberAnimation { target: addShift; property: "x"; to: -7; duration: Motion.panel(55) }
                                                            NumberAnimation { target: addShift; property: "x"; to: 7; duration: Motion.panel(80) }
                                                            NumberAnimation { target: addShift; property: "x"; to: -4; duration: Motion.panel(70) }
                                                            NumberAnimation { target: addShift; property: "x"; to: 0; duration: Motion.panel(90) }
                                                        }
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: remPane.justAdded ? "✓ Added" : "+ Remind"
                                                            color: root.remValid ? Colors.bg : Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        }
                                                        MouseArea {
                                                            id: addArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: remPane.submit()
                                                        }
                                                    }
                                                }

                                                Row {
                                                    spacing: 8
                                                    Repeater {
                                                        model: [
                                                            { l: "9 AM", h: 9, p: false },
                                                            { l: "12 PM", h: 12, p: true },
                                                            { l: "3 PM", h: 3, p: true },
                                                            { l: "6 PM", h: 6, p: true },
                                                            { l: "9 PM", h: 9, p: true }
                                                        ]
                                                        delegate: TimeChip {
                                                            required property var modelData
                                                            label: modelData.l
                                                            active: root.remHour === modelData.h && root.remMin === 0 && root.remPM === modelData.p
                                                            onClicked: {
                                                                root.remHour = modelData.h
                                                                root.remMin = 0
                                                                root.remPM = modelData.p
                                                            }
                                                        }
                                                    }
                                                }

                                                Text {
                                                    width: parent.width
                                                    height: 16
                                                    elide: Text.ElideRight
                                                    text: root.remValid
                                                        ? "Rings " + root.whenText(root.remWhenFor(root.selectedDate)) + "  ·  " + root.relativeDay(root.selectedDate).toLowerCase()
                                                        : "That time has already passed. Pick a later time or day"
                                                    color: root.remValid ? Colors.label2 : Theme.cDanger
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                }
                                            }

                                            ListView {
                                                id: remList
                                                y: remCol.height + 10
                                                width: parent.width
                                                height: parent.height - y
                                                clip: true
                                                spacing: 8
                                                boundsBehavior: Flickable.StopAtBounds
                                                model: ScriptModel {
                                                    values: root.remindersOn(root.selectedDate)
                                                    objectProp: "rid"
                                                }

                                                add: Transition {
                                                    ParallelAnimation {
                                                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                        NumberAnimation { property: "x"; from: -26; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                    }
                                                }
                                                remove: Transition {
                                                    ParallelAnimation {
                                                        NumberAnimation { property: "opacity"; to: 0; duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                        NumberAnimation { property: "x"; to: 34; duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
                                                    }
                                                }
                                                displaced: Transition {
                                                    NumberAnimation { properties: "x,y"; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                }

                                                delegate: G2Rect {
                                                    id: remItem
                                                    required property var modelData
                                                    required property int index
                                                    readonly property bool fired: modelData.fired
                                                    readonly property int h24: new Date(modelData.when).getHours()
                                                    readonly property int h12: h24 % 12 === 0 ? 12 : h24 % 12
                                                    readonly property int mins: new Date(modelData.when).getMinutes()
                                                    width: ListView.view.width
                                                    height: 48
                                                    radius: Theme.r(12)
                                                    color: Colors.fill2
                                                    opacity: fired ? 0.55 : 1
                                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                    MiniClock {
                                                        x: 10
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: 30
                                                        height: 30
                                                        hour12: remItem.h12
                                                        minute: remItem.mins
                                                        tint: remItem.fired ? Colors.label2 : Colors.wallAccent
                                                    }
                                                    Column {
                                                        x: 52
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - 52 - 40
                                                        spacing: 2
                                                        Text {
                                                            width: parent.width
                                                            text: remItem.modelData.text
                                                            color: Colors.fg
                                                            font.family: Appearance.font
                                                            font.pixelSize: 12
                                                            font.strikeout: remItem.fired
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            text: root.timeText(remItem.modelData.when) + (remItem.fired ? "  ·  rang" : "")
                                                            color: Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 11
                                                        }
                                                    }
                                                    Text {
                                                        id: remRemove
                                                        anchors.right: parent.right
                                                        anchors.rightMargin: 14
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "×"
                                                        color: remRemoveArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                        font.pixelSize: 17
                                                        scale: remRemoveArea.containsMouse ? 1.25 : 1
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        MouseArea {
                                                            id: remRemoveArea
                                                            anchors.fill: parent
                                                            anchors.margins: -6
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.removeReminder(remItem.modelData.rid)
                                                        }
                                                    }
                                                }
                                            }

                                            // empty state: a clock that just keeps spinning
                                            Column {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: remList.y + Math.max(0, (remList.height - height) / 2) - 6
                                                spacing: 10
                                                opacity: remList.count === 0 ? 1 : 0
                                                visible: opacity > 0.01
                                                Behavior on opacity { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                MiniClock {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    width: 54
                                                    height: 54
                                                    spin: true
                                                    tint: Colors.label2
                                                }
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: "No reminders for " + root.relativeDay(root.selectedDate).toLowerCase()
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 12
                                                }
                                            }

                                            ClockPicker {
                                                id: remPicker
                                                hour12: root.remHour
                                                minute: root.remMin
                                                pm: root.remPM
                                                onHourPicked: function(value) { root.remHour = value }
                                                onMinutePicked: function(value) { root.remMin = value }
                                                onPmPicked: function(value) { root.remPM = value }
                                                onDismissed: {
                                                    shown = false
                                                    overlay.forceActiveFocus()
                                                }
                                            }

                                            Connections {
                                                target: root
                                                function onPageChanged() { remPicker.shown = false }
                                                function onCalTabChanged() { remPicker.shown = false }
                                                function onOpenedChanged() { if (!root.opened) remPicker.shown = false }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // PLAYER TAB: artwork and controls on the left, fluid synced lyrics on the right
                        Page {
                            index: 1
                            currentPage: root.page

                            // CAVA background visualizer
                            Canvas {
                                property string themeKey: [Colors.wallAccent, Colors.label2, Colors.fg, Theme.shapeScale].join()
                                onThemeKeyChanged: requestPaint()
                                id: musicCanvas
                                z: 0
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 96
                                antialiasing: false
                                opacity: root.playbackStatus === "Playing" ? 0.8 : 0.3
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(500); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)

                                    const bars = root.cavaSmooth
                                    const count = bars.length
                                    if (count < 1)
                                        return

                                    const gap = count > 70 ? 1 : 3
                                    const barWidth = Math.max(1, (width - gap * (count - 1)) / count)

                                    ctx.fillStyle = Colors.wallAccent
                                    ctx.globalAlpha = 0.42

                                    for (let i = 0; i < count; i++) {
                                        const l0 = bars[Math.max(0, i - 1)], l1 = bars[i], l2 = bars[Math.min(count - 1, i + 1)]
                                        const level = Math.max(0, Math.min(8, l0 * 0.25 + l1 * 0.5 + l2 * 0.25)) / 8
                                        const barHeight = Math.max(1, level * (height - 3))
                                        ctx.fillRect(i * (barWidth + gap), height - barHeight, barWidth, barHeight)
                                    }

                                    ctx.globalAlpha = 1
                                }

                                Component.onCompleted: requestPaint()
                            }

                            // Left: artwork, title, controls
                            Item {
                                id: musicLeft
                                z: 1
                                x: 8
                                y: 6
                                width: 290
                                height: parent.height - 86

                                RoundedImage {
                                    id: bigArt
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 240
                                    height: 240
                                    radius: Theme.r(22)
                                    source: root.artUrl
                                    scale: 0.94 + 0.06 * root.trackReveal
                                    TapHandler {
                                        onTapped: {
                                            if (tapCount === 2) artSpin.restart()
                                            else if (tapCount === 3) heartPop.restart()
                                        }
                                    }
                                    NumberAnimation { id: artSpin; target: bigArt; property: "rotation"; from: 0; to: 720; duration: Motion.panel(700); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                    Text {
                                        id: bigHeart
                                        z: 5
                                        anchors.centerIn: parent
                                        text: "♥"
                                        color: Colors.wallAccent
                                        font.pixelSize: 64
                                        opacity: 0
                                        scale: 0.4
                                        transform: Translate { id: heartShift }
                                    }
                                    ParallelAnimation {
                                        id: heartPop
                                        NumberAnimation { target: bigHeart; property: "scale"; from: 0.4; to: 1.25; duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                        NumberAnimation { target: heartShift; property: "y"; from: 0; to: -42; duration: Motion.panel(700); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                        SequentialAnimation {
                                            NumberAnimation { target: bigHeart; property: "opacity"; to: 0.95; duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                            PauseAnimation { duration: Motion.panel(280) }
                                            NumberAnimation { target: bigHeart; property: "opacity"; to: 0; duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                        }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "音楽"
                                        color: Colors.wallAccent
                                        font.pixelSize: 64
                                        opacity: bigArt.status === Image.Ready ? 0 : 1
                                        Behavior on opacity { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    }
                                }

                                Column {
                                    y: 256
                                    width: parent.width
                                    spacing: 8
                                    opacity: root.trackReveal
                                    transform: Translate { y: (1 - root.trackReveal) * 10 }

                                    Item {
                                        id: titleViewport
                                        width: parent.width
                                        height: 32
                                        clip: true

                                        Text {
                                            id: songTitleText
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.trackTitle
                                            color: Colors.fg
                                            font.family: Appearance.font
                                            font.pixelSize: 20
                                            width: implicitWidth
                                            property real travel: Math.max(0, implicitWidth - titleViewport.width)

                                            onTextChanged: Qt.callLater(function() {
                                                if (titleMarquee.running) titleMarquee.restart()
                                                else songTitleText.x = 0
                                            })
                                        }

                                        // Slides to the end, pauses, slides back, pauses.
                                        SequentialAnimation {
                                            id: titleMarquee
                                            loops: Animation.Infinite
                                            running: root.page === 1 && songTitleText.travel > 4
                                            onStopped: songTitleText.x = 0

                                            PauseAnimation { duration: Motion.panel(1400) }
                                            NumberAnimation {
                                                target: songTitleText
                                                property: "x"
                                                to: -songTitleText.travel
                                                duration: Motion.panel(Math.max(2500, songTitleText.travel * 38))
                                                easing.type: Easing.InOutSine
                                            }
                                            PauseAnimation { duration: Motion.panel(1200) }
                                            NumberAnimation {
                                                target: songTitleText
                                                property: "x"
                                                to: 0
                                                duration: Motion.panel(Math.max(1500, songTitleText.travel * 25))
                                                easing.type: Easing.InOutSine
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: root.trackArtist
                                        color: Colors.label2
                                        font.family: Appearance.font
                                        font.pixelSize: 13
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: root.playbackStatus
                                        color: Colors.wallAccent
                                        font.family: Appearance.font
                                        font.pixelSize: 11
                                    }
                                }

                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    spacing: 26

                                    IconButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        glyph: "⇄"
                                        size: 20
                                        tint: root.shuffleOn ? Colors.wallAccent : Colors.label2
                                        onClicked: root.toggleShuffle()
                                    }

                                    IconButton {
                                        glyph: "󰒮"
                                        tint: Colors.fg
                                        onClicked: previousTrack.running = true
                                    }
                                    IconButton {
                                        glyph: "󰐊"
                                        altGlyph: "󰏤"
                                        showAlt: root.playbackStatus === "Playing"
                                        tint: Colors.wallAccent
                                        onClicked: {
                                            playPause.running = true
                                            // Feel instant; playerctl status catches up on the next tick.
                                            root.playbackStatus = root.playbackStatus === "Playing" ? "Paused" : "Playing"
                                        }
                                    }
                                    IconButton {
                                        glyph: "󰒭"
                                        tint: Colors.fg
                                        onClicked: nextTrack.running = true
                                    }
                                    IconButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        glyph: root.loopMode === "Track" ? "↻¹" : "↻"
                                        size: 20
                                        tint: root.loopMode !== "None" ? Colors.wallAccent : Colors.label2
                                        onClicked: root.cycleLoop()
                                    }
                                }
                            }

                            // Right: lyrics
                            LyricsView {
                                id: musicLyrics
                                z: 1
                                x: 330
                                y: 0
                                width: parent.width - 330 - 8
                                height: parent.height - 84
                                lines: root.lyricsLines
                                index: root.lyricIndex
                                status: root.lyricsStatus
                                plain: root.lyricsPlain
                                pixelSize: 26
                                onLineClicked: t => root.seekToTime(t)
                            }

                            // Bottom seek slider
                            Column {
                                id: seekArea
                                z: 3
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                anchors.bottomMargin: 7
                                spacing: 4

                                Item {
                                    width: parent.width
                                    height: 12

                                    Text {
                                        anchors.left: parent.left
                                        text: root.formatTrackTime(root.trackPosition)
                                        color: Colors.label2
                                        font.family: Appearance.font
                                        font.pixelSize: 10
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        text: root.formatTrackTime(root.trackDuration)
                                        color: Colors.label2
                                        font.family: Appearance.font
                                        font.pixelSize: 10
                                    }
                                }

                                SeekBar {
                                    width: parent.width
                                    position: root.trackPosition
                                    duration: root.trackDuration
                                    onSeekStart: root.seekBegin()
                                    onSeekTo: p => root.seekMove(p)
                                    onSeekEnd: commit => root.seekFinish(commit)
                                }
                            }
                        }

                        // CLOCK TAB: hands sweep continuously
                        Page {
                            index: 2
                            currentPage: root.page

                            Row {
                                anchors.fill: parent
                                spacing: 40

                                Item {
                                    width: parent.height
                                    height: parent.height

                                    G2Rect {
                                        id: clockFace
                                        width: Math.min(parent.height - 12, 400)
                                        height: width
                                        anchors.centerIn: parent
                                        radius: width / 2
                                        color: "transparent"
                                        border.width: Preferences.bw(0)
                                        border.color: "transparent"
                                        transform: Translate { id: cwShift }

                                        // inner hairline ring
                                        G2Rect {
                                            anchors.centerIn: parent
                                            width: parent.width - 6
                                            height: width
                                            radius: width / 2
                                            color: "transparent"
                                            border.width: Preferences.bw(1)
                                            border.color: Colors.hairline
                                            opacity: 0.55
                                        }
                                        // date window
                                        Column {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: parent.height * 0.63
                                            spacing: 2
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: root.jp ? root.dayName(root.now, true) : Qt.formatDate(root.now, "ddd").toUpperCase()
                                                color: Colors.wallAccent
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                                font.letterSpacing: 2
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: root.jp ? (root.now.getMonth() + 1) + "月" + root.now.getDate() + "日" : Qt.formatDate(root.now, "d MMM")
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                            }
                                        }
                                        // tap the face to cycle numeral styles
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.setClockStyle(root.clockStyle + 1)
                                        }

                                        Repeater {
                                            model: 60
                                            delegate: Rectangle {
                                                required property int index
                                                width: index % 5 === 0 ? 3 : 1
                                                height: index % 5 === 0 ? 12 : 5
                                                opacity: index % 5 === 0 ? 0.9 : 0.45
                                                x: clockFace.width / 2 - width / 2
                                                y: 7
                                                transformOrigin: Item.Bottom
                                                rotation: index * 6
                                                color: Colors.label2
                                            }
                                        }

                                        Repeater {
                                            model: 12
                                            delegate: Text {
                                                required property int index
                                                property real angle: index * Math.PI / 6
                                                text: root.clockNumeral(index)
                                                visible: root.clockStyle !== 0
                                                color: Colors.fg
                                                font.family: Appearance.font
                                                font.pixelSize: 18
                                                x: clockFace.width / 2 + Math.sin(angle) * clockFace.width * 0.37 - width / 2
                                                y: clockFace.height / 2 - Math.cos(angle) * clockFace.height * 0.37 - height / 2
                                            }
                                        }

                                        G2Rect {
                                            width: 5
                                            height: clockFace.height * 0.25
                                            radius: Theme.r(3)
                                            x: clockFace.width / 2 - width / 2
                                            y: clockFace.height / 2 - height
                                            transformOrigin: Item.Bottom
                                            rotation: root.clockHours * 30 + root.timeWarp
                                            color: Colors.fg
                                        }
                                        G2Rect {
                                            width: 3
                                            height: clockFace.height * 0.34
                                            radius: Theme.r(2)
                                            x: clockFace.width / 2 - width / 2
                                            y: clockFace.height / 2 - height
                                            transformOrigin: Item.Bottom
                                            rotation: root.clockMinutes * 6 + root.timeWarp * 2
                                            color: Colors.wallAccent
                                        }
                                        G2Rect {
                                            width: 2
                                            height: clockFace.height * 0.38
                                            radius: Theme.r(2)
                                            x: clockFace.width / 2 - width / 2
                                            y: clockFace.height / 2 - height
                                            transformOrigin: Item.Bottom
                                            rotation: root.clockSeconds * 6 + root.timeWarp * 3
                                            color: Colors.label2
                                            visible: root.showSeconds
                                        }
                                        G2Rect {
                                            width: 12
                                            height: 12
                                            radius: Theme.r(6)
                                            anchors.centerIn: parent
                                            color: Colors.wallAccent
                                            MouseArea {
                                                anchors.fill: parent
                                                anchors.margins: -12
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.capTap()
                                            }
                                        }
                                    }
                                }

                                Column {
                                    id: clockRight
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - parent.height - 40
                                    spacing: 22

                                    // Clock / Timer switch with a sliding pill
                                    Item {
                                        id: modePicker
                                        width: 202
                                        height: 34

                                        G2Rect {
                                            y: 2
                                            width: 96
                                            height: 30
                                            radius: Theme.r(16)
                                            color: Colors.surface2
                                            x: root.clockMode === "timer" ? 100 : 0
                                            Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        Repeater {
                                            model: ["clock", "timer"]
                                            delegate: Item {
                                                required property string modelData
                                                required property int index
                                                x: index * 100
                                                y: 2
                                                width: 96
                                                height: 30
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: root.jp ? (parent.modelData === "clock" ? "時計" : "タイマー")
                                                        : parent.modelData.charAt(0).toUpperCase() + parent.modelData.slice(1)
                                                    color: root.clockMode === parent.modelData ? Colors.fg : Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.clockMode = parent.modelData
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        width: parent.width
                                        height: 280

                                        // Clock readout
                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 13
                                            opacity: root.clockMode === "clock" ? 1 : 0
                                            visible: opacity > 0.01
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            transform: Translate {
                                                x: root.clockMode === "clock" ? 0 : -36
                                                Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }

                                            Text {
                                                text: root.clockText()
                                                color: Colors.fg
                                                font.family: Appearance.fontClock
                                                font.pixelSize: 48
                                            }
                                            Text {
                                                text: root.dateLong(root.now)
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 16
                                            }

                                            // the day as a squiggly line: hover to scrub through the day, click to flip the readout
                                            Item {
                                                id: dayBox
                                                width: 260
                                                height: 52
                                                property int mode: 0                       // 0 = % left, 1 = time left, 2 = % gone
                                                readonly property real progress: root.dayProgress()
                                                readonly property bool hovering: squiggleArea.containsMouse
                                                property real hoverFrac: 0
                                                property real hv: hovering ? 1 : 0         // hover strength, eased
                                                property real wobble: 0                    // click kick, decays to 0
                                                Behavior on hv { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                Behavior on hoverFrac { NumberAnimation { duration: Motion.panel(90); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                NumberAnimation { id: wobbleAnim; target: dayBox; property: "wobble"; from: 1; to: 0; duration: Motion.panel(1100); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

                                                function timeAt(frac) {
                                                    const t = Math.max(0, Math.min(86399, Math.round(frac * 86400)))
                                                    const h = Math.floor(t / 3600)
                                                    const m = Math.floor((t % 3600) / 60)
                                                    if (root.clock24h) return root.pad2(h) + ":" + root.pad2(m)
                                                    return (h % 12 === 0 ? 12 : h % 12) + ":" + root.pad2(m) + (h >= 12 ? " PM" : " AM")
                                                }

                                                function leftText() {
                                                    const left = Math.max(0, Math.round((1 - progress) * 86400))
                                                    const h = Math.floor(left / 3600)
                                                    const m = Math.floor((left % 3600) / 60)
                                                    return h > 0 ? h + "h " + m + "m" : m + "m"
                                                }

                                                readonly property string label: {
                                                    if (hovering) {
                                                        const pct = Math.round(hoverFrac * 100)
                                                        return timeAt(hoverFrac) + "  ·  " + pct + "%  " + (hoverFrac <= progress ? root.tr("done", "経過") : root.tr("ahead", "これから"))
                                                    }
                                                    if (mode === 1) return leftText() + " " + root.tr("left today", "残り")
                                                    if (mode === 2) return Math.round(progress * 100) + "% " + root.tr("of the day gone", "経過")
                                                    return Math.round((1 - progress) * 100) + "% " + root.tr("of the day left", "残り")
                                                }

                                                Text {
                                                    id: dayLabel
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    text: dayBox.label
                                                    color: dayBox.hovering ? Colors.wallAccent : Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 12
                                                    scale: 1 + 0.06 * dayBox.wobble
                                                    transformOrigin: Item.Left
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    onTextChanged: if (!dayBox.hovering) labelFade.restart()
                                                    SequentialAnimation {
                                                        id: labelFade
                                                        NumberAnimation { target: dayLabel; property: "opacity"; to: 0.2; duration: Motion.panel(70) }
                                                        NumberAnimation { target: dayLabel; property: "opacity"; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                    }
                                                }

                                                Text {
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    text: dayBox.hovering ? "" : root.tr("tap to switch", "タップで切替")
                                                    color: Colors.label2
                                                    opacity: dayBox.hovering ? 0 : 0.45
                                                    font.family: Appearance.font
                                                    font.pixelSize: 10
                                                    anchors.topMargin: 3
                                                }

                                                Canvas {
                                                    property string themeKey: [Colors.wallAccent, Colors.label2, Colors.fg, Theme.shapeScale].join()
                                                    onThemeKeyChanged: requestPaint()
                                                    id: daySquiggle
                                                    anchors.left: parent.left
                                                    anchors.bottom: parent.bottom
                                                    width: parent.width
                                                    height: 32
                                                    antialiasing: true
                                                    property real phase: 0

                                                    onPaint: {
                                                        const ctx = getContext("2d")
                                                        ctx.clearRect(0, 0, width, height)
                                                        const mid = height / 2
                                                        const hx = dayBox.hoverFrac * width
                                                        const endX = Math.max(0, Math.min(width, width * dayBox.progress))
                                                        // the wave swells under the cursor and kicks when clicked
                                                        const waveY = function(x) {
                                                            const d = (x - hx) / 38
                                                            const bump = dayBox.hv * 6.5 * Math.exp(-d * d)
                                                            const amp = Math.min(13, (3.2 + bump) * (1 + 1.4 * dayBox.wobble))
                                                            return mid + Math.sin(x * 0.11 + phase) * amp
                                                        }
                                                        ctx.lineCap = Theme.shapeScale < 0.25 ? "butt" : "round"
                                                        ctx.lineJoin = "round"

                                                        // the rest of the day, faint
                                                        ctx.lineWidth = 2
                                                        ctx.globalAlpha = 0.28
                                                        ctx.strokeStyle = Colors.label2
                                                        ctx.beginPath()
                                                        for (let x = endX; x <= width; x += 2) {
                                                            if (x === endX) ctx.moveTo(x, waveY(x))
                                                            else ctx.lineTo(x, waveY(x))
                                                        }
                                                        ctx.stroke()

                                                        // the part that is gone
                                                        ctx.lineWidth = 2.6
                                                        ctx.globalAlpha = 1
                                                        ctx.strokeStyle = Colors.wallAccent
                                                        ctx.beginPath()
                                                        for (let x = 0; x <= endX; x += 2) {
                                                            if (x === 0) ctx.moveTo(x, waveY(x))
                                                            else ctx.lineTo(x, waveY(x))
                                                        }
                                                        ctx.stroke()

                                                        // "now" dot, pulses on click
                                                        ctx.fillStyle = Colors.wallAccent
                                                        ctx.beginPath()
                                                        ctx.arc(endX, waveY(endX), 4 + 2.5 * dayBox.wobble, 0, Math.PI * 2)
                                                        ctx.fill()

                                                        // scrub marker under the cursor
                                                        if (dayBox.hv > 0.01) {
                                                            ctx.globalAlpha = 0.5 * dayBox.hv
                                                            ctx.lineWidth = 1
                                                            ctx.strokeStyle = Colors.fg
                                                            ctx.beginPath()
                                                            ctx.moveTo(hx, 2)
                                                            ctx.lineTo(hx, height - 2)
                                                            ctx.stroke()
                                                            ctx.globalAlpha = dayBox.hv
                                                            ctx.fillStyle = hx <= endX ? Colors.wallAccent : Colors.fg
                                                            ctx.beginPath()
                                                            ctx.arc(hx, waveY(hx), 3 + 2 * dayBox.hv, 0, Math.PI * 2)
                                                            ctx.fill()
                                                        }
                                                        ctx.globalAlpha = 1
                                                    }

                                                    FrameAnimation {
                                                        running: root.opened && root.page === 2 && root.clockMode === "clock"
                                                        onTriggered: {
                                                            daySquiggle.phase += frameTime * (3.2 + 4 * dayBox.hv + 8 * dayBox.wobble)
                                                            daySquiggle.requestPaint()
                                                        }
                                                    }
                                                    Component.onCompleted: requestPaint()
                                                }

                                                MouseArea {
                                                    id: squiggleArea
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 40
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onPositionChanged: mouse => dayBox.hoverFrac = Math.max(0, Math.min(1, mouse.x / width))
                                                    onEntered: dayBox.hoverFrac = Math.max(0, Math.min(1, mouseX / width))
                                                    onClicked: {
                                                        dayBox.mode = (dayBox.mode + 1) % 3
                                                        wobbleAnim.restart()
                                                        if (Math.round((1 - dayBox.progress) * 100) === 50 && dayBox.mode === 0) root.eggFlash(root.tr("halfway there", "ちょうど半分"))
                                                    }
                                                }
                                            }

                                            // four plain dots: 12/24 hour, seconds, kanji numerals, shape (tap to cycle corners)
                                            Row {
                                                spacing: 16
                                                Repeater {
                                                    model: 4
                                                    delegate: Item {
                                                        id: optDot
                                                        required property int index
                                                        readonly property bool on: index === 0 ? root.clock24h
                                                            : (index === 1 ? root.showSeconds
                                                            : (index === 2 ? root.clockStyle === 3 : Theme.shapeName !== "default"))
                                                        width: 18
                                                        height: 18

                                                        G2Rect {
                                                            id: dotRipple
                                                            anchors.centerIn: parent
                                                            width: 10
                                                            height: 10
                                                            radius: Theme.r(5)
                                                            color: "transparent"
                                                            border.width: Preferences.bw(1.5)
                                                            border.color: Colors.wallAccent
                                                            opacity: 0
                                                            scale: 1
                                                        }
                                                        ParallelAnimation {
                                                            id: dotBurst
                                                            NumberAnimation { target: dotRipple; property: "scale"; from: 1; to: 2.6; duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                            SequentialAnimation {
                                                                NumberAnimation { target: dotRipple; property: "opacity"; to: 0.6; duration: Motion.panel(70) }
                                                                NumberAnimation { target: dotRipple; property: "opacity"; to: 0; duration: Motion.panel(350); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                            }
                                                        }
                                                        G2Rect {
                                                            anchors.centerIn: parent
                                                            width: optDot.on ? 10 : 8
                                                            height: width
                                                            radius: Theme.circle(width)
                                                            color: optDot.on ? Colors.wallAccent : Qt.alpha(Colors.wallAccent, 0)
                                                            border.width: 1.5
                                                            border.color: optDot.on ? Colors.wallAccent : Colors.label2
                                                            scale: dotArea.pressed ? 0.7 : (dotArea.containsMouse ? 1.3 : 1)
                                                            Behavior on width { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on border.color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        }
                                                        MouseArea {
                                                            id: dotArea
                                                            anchors.fill: parent
                                                            anchors.margins: -5
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                dotBurst.restart()
                                                                if (optDot.index === 0) root.setClock24h(!root.clock24h)
                                                                else if (optDot.index === 1) root.setShowSeconds(!root.showSeconds)
                                                                else if (optDot.index === 3) Theme.cycleShape(1)
                                                                else root.setClockStyle(root.clockStyle === 3 ? 1 : 3)
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // the theme's palette as little pills (hover one to read its name and hex)
                                            Item {
                                                id: paletteBox
                                                width: 260
                                                height: 58
                                                property int hovered: -1
                                                property string caption: ""
                                                // lightest first, darkest last (re-sorted automatically whenever the theme changes)
                                                readonly property var swatches: [
                                                    { name: "text", c: Colors.fg },
                                                    { name: "accent", c: Colors.wallAccent },
                                                    { name: "label", c: Colors.label2 },
                                                    { name: "surface", c: Colors.surface2 },
                                                    { name: "fill", c: Colors.fill3 },
                                                    { name: "deep fill", c: Colors.fill2 }
                                                ].sort((a, b) => b.c.hslLightness - a.c.hslLightness)
                                                onHoveredChanged: if (hovered >= 0) caption = swatches[hovered].name + "   " + String(swatches[hovered].c)

                                                Row {
                                                    spacing: 10
                                                    Repeater {
                                                        model: paletteBox.swatches
                                                        delegate: G2Rect {
                                                            id: sw
                                                            required property var modelData
                                                            required property int index
                                                            readonly property bool hot: paletteBox.hovered === index
                                                            width: 16
                                                            height: 34
                                                            radius: Theme.r(8)
                                                            color: modelData.c
                                                            scale: hot ? 1.18 : 1
                                                            Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                anchors.margins: -3
                                                                hoverEnabled: true
                                                                onContainsMouseChanged: {
                                                                    if (containsMouse) paletteBox.hovered = sw.index
                                                                    else if (paletteBox.hovered === sw.index) paletteBox.hovered = -1
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                Text {
                                                    y: 44
                                                    text: paletteBox.caption
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    opacity: paletteBox.hovered >= 0 ? 1 : 0
                                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                }
                                            }
                                        }

                                        // Timer: drag the ring or scroll over it, or tap a preset.
                                        Item {
                                            id: timerPane
                                            anchors.fill: parent
                                            opacity: root.clockMode === "timer" ? 1 : 0
                                            visible: opacity > 0.01
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            transform: Translate {
                                                x: root.clockMode === "timer" ? 0 : 36
                                                Behavior on x { NumberAnimation { duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }

                                            // soft breathing halo while counting down
                                            G2Rect {
                                                id: timerHalo
                                                anchors.centerIn: timerRing
                                                width: timerRing.width + 8
                                                height: width
                                                radius: Theme.circle(width)
                                                color: "transparent"
                                                border.width: Preferences.bw(2)
                                                border.color: Colors.wallAccent
                                                opacity: 0

                                                SequentialAnimation {
                                                    running: root.timerRunning && timerPane.visible
                                                    loops: Animation.Infinite
                                                    ParallelAnimation {
                                                        NumberAnimation { target: timerHalo; property: "opacity"; to: 0.35; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                        NumberAnimation { target: timerHalo; property: "scale"; to: 1.07; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                    }
                                                    ParallelAnimation {
                                                        NumberAnimation { target: timerHalo; property: "opacity"; to: 0; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                        NumberAnimation { target: timerHalo; property: "scale"; to: 1.0; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                    }
                                                    onStopped: {
                                                        timerHalo.opacity = 0
                                                        timerHalo.scale = 1
                                                    }
                                                }
                                            }

                                            Canvas {
                                                property string themeKey: [Colors.wallAccent, Colors.label2, Colors.fg, Theme.shapeScale].join()
                                                onThemeKeyChanged: requestPaint()
                                                id: timerRing
                                                width: 200
                                                height: 200
                                                anchors.verticalCenter: parent.verticalCenter
                                                antialiasing: true

                                                property real goal: root.timerTotal > 0
                                                    ? Math.max(0, Math.min(1, root.timerRemaining / root.timerTotal))
                                                    : 0
                                                // glides: linear while counting down, springy when the time is set
                                                property real shown: goal
                                                Behavior on shown {
                                                    NumberAnimation {
                                                        duration: Motion.panel(root.timerRunning ? 120 : 520)
                                                        easing.type: root.timerRunning ? Easing.Linear : Easing.OutCubic
                                                    }
                                                }
                                                property bool done: root.timerFinished
                                                onShownChanged: requestPaint()
                                                onDoneChanged: requestPaint()

                                                onPaint: {
                                                    const ctx = getContext("2d")
                                                    ctx.clearRect(0, 0, width, height)
                                                    const cx = width / 2
                                                    const cy = height / 2
                                                    const r = width / 2 - 10

                                                    // one tick per minute around the dial, a longer one every five
                                                    ctx.strokeStyle = Colors.label2
                                                    ctx.lineCap = Theme.shapeScale < 0.25 ? "butt" : "round"
                                                    for (let i = 0; i < 60; i++) {
                                                        const a = i * Math.PI / 30
                                                        const long = i % 5 === 0
                                                        const r0 = r - (long ? 19 : 15)
                                                        const r1 = r - 12
                                                        ctx.globalAlpha = long ? 0.45 : 0.22
                                                        ctx.lineWidth = long ? 2 : 1
                                                        ctx.beginPath()
                                                        ctx.moveTo(cx + Math.sin(a) * r0, cy - Math.cos(a) * r0)
                                                        ctx.lineTo(cx + Math.sin(a) * r1, cy - Math.cos(a) * r1)
                                                        ctx.stroke()
                                                    }

                                                    ctx.lineWidth = 8
                                                    ctx.globalAlpha = 0.22
                                                    ctx.strokeStyle = Colors.label2
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                                    ctx.stroke()

                                                    const fill = done ? 1 : shown
                                                    if (fill > 0.003) {
                                                        const end = -Math.PI / 2 + Math.PI * 2 * fill
                                                        ctx.globalAlpha = 1
                                                        ctx.strokeStyle = Colors.wallAccent
                                                        ctx.beginPath()
                                                        ctx.arc(cx, cy, r, -Math.PI / 2, end)
                                                        ctx.stroke()

                                                        // glowing head
                                                        if (fill < 0.997) {
                                                            ctx.fillStyle = Colors.wallAccent
                                                            ctx.beginPath()
                                                            ctx.arc(cx + Math.cos(end) * r, cy + Math.sin(end) * r, 7, 0, Math.PI * 2)
                                                            ctx.fill()
                                                        }
                                                    }
                                                    ctx.globalAlpha = 1
                                                }
                                                Component.onCompleted: requestPaint()

                                                SequentialAnimation on opacity {
                                                    running: root.timerFinished
                                                    loops: Animation.Infinite
                                                    NumberAnimation { to: 0.35; duration: Motion.panel(500); easing.type: Easing.InOutSine }
                                                    NumberAnimation { to: 1; duration: Motion.panel(500); easing.type: Easing.InOutSine }
                                                    onStopped: timerRing.opacity = 1
                                                }
                                            }

                                            // drag the dial to set minutes, scroll to nudge by a minute
                                            MouseArea {
                                                anchors.fill: timerRing
                                                hoverEnabled: true
                                                cursorShape: root.timerRunning ? Qt.ArrowCursor : Qt.PointingHandCursor

                                                function setFrom(x, y) {
                                                    if (root.timerRunning) return
                                                    const dx = x - width / 2
                                                    const dy = y - height / 2
                                                    if (Math.sqrt(dx * dx + dy * dy) < width * 0.26) return
                                                    let a = Math.atan2(dx, -dy)
                                                    if (a < 0) a += Math.PI * 2
                                                    let minutes = Math.round(a / (Math.PI * 2) * 60)
                                                    if (minutes === 0) minutes = 60
                                                    if (minutes * 60 !== root.timerTotal) root.setTimer(minutes * 60)
                                                }

                                                onPressed: mouse => setFrom(mouse.x, mouse.y)
                                                onPositionChanged: mouse => { if (pressed) setFrom(mouse.x, mouse.y) }
                                                onWheel: wheel => root.adjustTimer(wheel.angleDelta.y > 0 ? 60 : -60)
                                            }

                                            Column {
                                                id: timerReadout
                                                anchors.centerIn: timerRing
                                                spacing: 2
                                                scale: 1

                                                SequentialAnimation on scale {
                                                    running: root.timerFinished
                                                    loops: Animation.Infinite
                                                    NumberAnimation { to: 1.08; duration: Motion.panel(450); easing.type: Easing.InOutSine }
                                                    NumberAnimation { to: 1; duration: Motion.panel(450); easing.type: Easing.InOutSine }
                                                    onStopped: timerReadout.scale = 1
                                                }

                                                RollText {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: root.timerText(root.timerRemaining)
                                                    tint: root.timerFinished ? Colors.wallAccent : Colors.fg
                                                    family: Appearance.fontClock
                                                    size: 38
                                                }
                                                Text {
                                                    id: timerSub
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: root.timerFinished ? root.tr("Time's up", "時間です")
                                                        : root.timerRunning ? root.tr("remaining", "残り")
                                                        : root.tr("of ", "全 ") + root.timerText(root.timerTotal)
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    onTextChanged: subFade.restart()
                                                    NumberAnimation { id: subFade; target: timerSub; property: "opacity"; from: 0.2; to: 1; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                }
                                            }

                                            Column {
                                                x: 232
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 220
                                                spacing: 18

                                                Text {
                                                    id: timerHint
                                                    width: parent.width
                                                    text: root.timerRunning ? root.tr("Counting down…", "カウントダウン中…")
                                                        : root.timerFinished ? root.tr("All done. Restart or set a new time.", "完了。もう一度、または新しい時間を設定")
                                                        : root.tr("Drag the ring or scroll over it to set the time", "リングをドラッグかスクロールして時間を設定")
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 11
                                                    wrapMode: Text.WordWrap
                                                    onTextChanged: hintFade.restart()
                                                    NumberAnimation { id: hintFade; target: timerHint; property: "opacity"; from: 0; to: 1; duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                }

                                                Row {
                                                    spacing: 6
                                                    opacity: root.timerRunning ? 0.4 : 1
                                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Repeater {
                                                        model: [5, 10, 25, 45]
                                                        delegate: TimeChip {
                                                            required property int modelData
                                                            label: modelData + "m"
                                                            active: !root.timerRunning && root.timerTotal === modelData * 60
                                                            onClicked: if (!root.timerRunning) root.setTimer(modelData * 60)
                                                        }
                                                    }
                                                }

                                                Row {
                                                    spacing: 8

                                                    Repeater {
                                                        model: [-60, 60]
                                                        delegate: G2Rect {
                                                            required property int modelData
                                                            width: 106
                                                            height: 34
                                                            radius: Theme.r(16)
                                                            color: adjustArea.containsMouse ? Qt.lighter(Colors.surface2, 1.25) : Colors.surface2
                                                            scale: adjustArea.pressed ? 0.9 : (adjustArea.containsMouse ? 1.04 : 1)
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Behavior on scale { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: parent.modelData < 0 ? root.tr("−  1 min", "−  1分") : root.tr("+  1 min", "+  1分")
                                                                color: Colors.fg
                                                                font.family: Appearance.font
                                                                font.pixelSize: 11
                                                            }
                                                            MouseArea {
                                                                id: adjustArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.adjustTimer(parent.modelData)
                                                            }
                                                        }
                                                    }
                                                }

                                                Row {
                                                    spacing: 10

                                                    G2Rect {
                                                        width: 160
                                                        height: 50
                                                        radius: Theme.r(22)
                                                        color: Colors.wallAccent
                                                        scale: startArea.pressed ? 0.93 : (startArea.containsMouse ? 1.04 : 1)
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                        Row {
                                                            anchors.centerIn: parent
                                                            spacing: 10

                                                            IconButton {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                glyph: "󰐊"
                                                                altGlyph: "󰏤"
                                                                showAlt: root.timerRunning
                                                                tint: Colors.bg
                                                                size: 19
                                                                clickable: false
                                                            }
                                                            Text {
                                                                id: startLabel
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: root.timerRunning ? root.tr("Pause", "一時停止")
                                                                    : root.timerFinished ? root.tr("Restart", "もう一度")
                                                                    : root.timerRemaining < root.timerTotal ? root.tr("Resume", "再開")
                                                                    : root.tr("Start", "開始")
                                                                color: Colors.bg
                                                                font.family: Appearance.font
                                                                font.pixelSize: 12
                                                                onTextChanged: startLabelPop.restart()
                                                                ParallelAnimation {
                                                                    id: startLabelPop
                                                                    NumberAnimation { target: startLabel; property: "opacity"; from: 0; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                                    NumberAnimation { target: startLabel; property: "y"; from: 8; to: 0; duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                                }
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: startArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.toggleTimer()
                                                        }
                                                    }

                                                    G2Rect {
                                                        width: 50
                                                        height: 50
                                                        radius: Theme.r(22)
                                                        color: resetArea.containsMouse ? Qt.lighter(Colors.surface2, 1.25) : Colors.surface2
                                                        scale: resetArea.pressed ? 0.9 : (resetArea.containsMouse ? 1.06 : 1)
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Text {
                                                            id: resetGlyph
                                                            anchors.centerIn: parent
                                                            text: "↺"
                                                            color: Colors.fg
                                                            font.pixelSize: 22
                                                        }
                                                        NumberAnimation {
                                                            id: resetSpin
                                                            target: resetGlyph
                                                            property: "rotation"
                                                            from: 0
                                                            to: -360
                                                            duration: Motion.panel(560)
                                                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
                                                        }
                                                        MouseArea {
                                                            id: resetArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                resetSpin.restart()
                                                                root.resetTimer()
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // SCREEN TIME TAB: selectable hourly / daily / weekly / monthly / yearly views
                        Page {
                            index: 3
                            currentPage: root.page

                            Column {
                                anchors.fill: parent
                                spacing: 14

                                // Hero: today's total, an hour-by-hour sparkline, the average and the clear button
                                G2Rect {
                                    id: stHero
                                    property int hoverHour: -1
                                    property real peak: Math.max(900, Math.max.apply(null, (root.screenTimeHours || []).map(v => Number(v) || 0)))
                                    width: parent.width
                                    height: 92
                                    radius: Theme.r(22)
                                    color: Colors.fill2

                                    G2Rect {
                                        id: stBadge
                                        x: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 48
                                        height: 48
                                        radius: Theme.r(22)
                                        color: Colors.surface2
                                        scale: stBadgeArea.containsMouse ? 1.1 : 1
                                        rotation: stBadgeArea.containsMouse ? 12 : 0
                                        Behavior on scale { NumberAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        Behavior on rotation { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        Text {
                                            anchors.centerIn: parent
                                            text: "◷"
                                            color: Colors.wallAccent
                                            font.pixelSize: 24
                                        }
                                        MouseArea {
                                            id: stBadgeArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.eggFlash(root.tr("it's ", "ただいま ") + root.clockText())
                                                badgeSpin.restart()
                                            }
                                        }
                                        transform: Rotation { id: badgeRot; origin.x: 24; origin.y: 24; angle: 0 }
                                        NumberAnimation { id: badgeSpin; target: badgeRot; property: "angle"; from: 0; to: 720; duration: Motion.panel(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                    }

                                    Column {
                                        x: 82
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        Text {
                                            text: "TODAY"
                                            color: Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 10
                                            font.letterSpacing: 1.6
                                        }
                                        RollText {
                                            text: root.durationText(root.screenTimeTotalSeconds)
                                            size: 32
                                            family: Appearance.font
                                            tint: Colors.fg
                                        }
                                    }

                                    // 24 bars, one per hour; the current hour glows, hover any bar for its time
                                    Item {
                                        id: stSpark
                                        anchors.right: stAvg.left
                                        anchors.rightMargin: 36
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 24 * 10 + 23 * 3
                                        height: 68

                                        Row {
                                            spacing: 3
                                            Repeater {
                                                model: 24
                                                delegate: Item {
                                                    id: stBar
                                                    required property int index
                                                    property real usage: Math.max(0, Math.min(1, Number((root.screenTimeHours || [])[index] || 0) / stHero.peak))
                                                    property real grow: Math.max(0, Math.min(1, root.rowsReveal * 2 - index * 0.04))
                                                    property bool current: index === root.now.getHours()
                                                    width: 10
                                                    height: 48

                                                    G2Rect {
                                                        anchors.bottom: parent.bottom
                                                        width: parent.width
                                                        height: Math.max(3, parent.height * stBar.usage * stBar.grow)
                                                        radius: Theme.r(3)
                                                        color: stBar.usage <= 0 && !stBar.current ? Colors.surface2 : Colors.wallAccent
                                                        opacity: stBar.current ? 1 : (stBar.usage <= 0 ? 0.5 : 0.35 + stBar.usage * 0.5)
                                                        scale: stBarArea.containsMouse ? 1.25 : 1
                                                        transformOrigin: Item.Bottom
                                                        Behavior on height { NumberAnimation { duration: Motion.panel(400); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on opacity { NumberAnimation { duration: Motion.panel(250); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    MouseArea {
                                                        id: stBarArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onContainsMouseChanged: {
                                                            if (containsMouse) stHero.hoverHour = stBar.index
                                                            else if (stHero.hoverHour === stBar.index) stHero.hoverHour = -1
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            text: stHero.hoverHour >= 0
                                                ? root.pad2(stHero.hoverHour) + ":00  ·  " + root.durationShort(Number((root.screenTimeHours || [])[stHero.hoverHour] || 0))
                                                : "activity by hour"
                                            color: stHero.hoverHour >= 0 ? Colors.wallAccent : Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 10
                                            Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                    }

                                    Column {
                                        id: stAvg
                                        anchors.right: stClear.left
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 84
                                        spacing: 3
                                        Text {
                                            width: parent.width
                                            text: "AVG"
                                            color: Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 10
                                            font.letterSpacing: 1.4
                                            horizontalAlignment: Text.AlignRight
                                        }
                                        Text {
                                            width: parent.width
                                            text: root.durationText(root.screenTimeAverageSeconds)
                                            color: Colors.wallAccent
                                            font.family: Appearance.font
                                            font.pixelSize: 13
                                            horizontalAlignment: Text.AlignRight
                                        }
                                    }

                                    G2Rect {
                                        id: stClear
                                        anchors.right: parent.right
                                        anchors.rightMargin: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 32
                                        height: 32
                                        radius: Theme.r(16)
                                        color: clearDataMouse.containsMouse ? Colors.surface2 : "transparent"
                                        scale: clearDataMouse.pressed ? 0.88 : 1
                                        Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        Text {
                                            anchors.centerIn: parent
                                            text: "󰆴"
                                            color: clearDataMouse.containsMouse ? Colors.wallAccent : Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 16
                                            Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        MouseArea {
                                            id: clearDataMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: root.confirmClear = true
                                        }
                                    }
                                }

                                // Period picker: a compact capsule with a sliding highlight
                                G2Rect {
                                    id: periodPicker
                                    width: Math.min(parent.width, 460)
                                    height: 36
                                    radius: Theme.r(16)
                                    color: Colors.fill2
                                    property real tabW: (width - 8) / 5

                                    G2Rect {
                                        id: pill
                                        y: 4
                                        width: periodPicker.tabW
                                        height: 28
                                        radius: Theme.r(12)
                                        color: Colors.wallAccent
                                        x: 4 + Math.max(0, root.screenTimePeriods.indexOf(root.screenTimePeriod)) * periodPicker.tabW
                                        Behavior on x { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    }

                                    Repeater {
                                        model: root.screenTimePeriods
                                        delegate: Item {
                                            id: periodTab
                                            required property string modelData
                                            required property int index
                                            x: 4 + index * periodPicker.tabW
                                            y: 4
                                            width: periodPicker.tabW
                                            height: 28
                                            Text {
                                                anchors.centerIn: parent
                                                text: periodTab.modelData.charAt(0).toUpperCase() + periodTab.modelData.slice(1)
                                                color: root.screenTimePeriod === periodTab.modelData ? Colors.bg
                                                    : (periodTabArea.containsMouse ? Colors.fg : Colors.label2)
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                                scale: periodTabArea.pressed ? 0.92 : 1
                                                Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            }
                                            MouseArea {
                                                id: periodTabArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.screenTimePeriod = periodTab.modelData
                                            }
                                        }
                                    }
                                }

                                Flickable {
                                    id: rowsFlick
                                    width: parent.width
                                    height: parent.height - 92 - 36 - 14 * 2
                                    contentHeight: rowsColumn.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    Column {
                                        id: rowsColumn
                                        width: rowsFlick.width
                                        spacing: 8
                                        opacity: root.rowsReveal
                                        transform: Translate { y: (1 - root.rowsReveal) * 12 }

                                        Row {
                                            visible: root.screenTimePeriod === "hourly"
                                            width: parent.width
                                            height: 14
                                            Item { width: 142; height: 1 }
                                            Row {
                                                width: 24 * 18 + 23 * 2
                                                height: 14
                                                spacing: 2
                                                Repeater {
                                                    model: 24
                                                    delegate: Item {
                                                        required property int index
                                                        width: 18
                                                        height: 14
                                                        Text {
                                                            anchors.centerIn: parent
                                                            visible: index % 6 === 0
                                                            text: String(index).padStart(2, "0")
                                                            color: Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 10
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: periodModel
                                            delegate: G2Rect {
                                                id: usageRow
                                                required property var modelData
                                                required property int index
                                                property var entry: modelData
                                                property real shown: Math.max(0, Math.min(1, Number(entry.share || 0)))
                                                // rows glide in one after another
                                                property real prog: Math.max(0, Math.min(1, root.rowsReveal * 1.7 - index * 0.1))
                                                Behavior on shown { NumberAnimation { duration: Motion.panel(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                width: parent.width
                                                height: 30
                                                radius: Theme.r(12)
                                                color: usageHover.hovered ? Colors.fill2 : "transparent"
                                                opacity: prog
                                                transform: Translate { x: (1 - usageRow.prog) * -18 }
                                                Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                HoverHandler { id: usageHover }

                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 8
                                                    spacing: 8

                                                    Text {
                                                        width: 22
                                                        height: parent.height
                                                        text: root.appIcon(usageRow.entry.id)
                                                        color: Colors.wallAccent
                                                        font.family: Appearance.font
                                                        font.pixelSize: 17
                                                        verticalAlignment: Text.AlignVCenter
                                                        scale: usageHover.hovered ? 1.18 : 1
                                                        Behavior on scale { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }
                                                    Text {
                                                        width: 96
                                                        height: parent.height
                                                        text: usageRow.entry.name
                                                        color: usageHover.hovered ? Colors.wallAccent : Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                        verticalAlignment: Text.AlignVCenter
                                                        Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }

                                                    Item {
                                                        width: root.screenTimePeriod === "hourly"
                                                            ? (24 * 18 + 23 * 2)
                                                            : Math.max(90, parent.width - 276)
                                                        height: 20
                                                        anchors.verticalCenter: parent.verticalCenter

                                                        Row {
                                                            visible: root.screenTimePeriod === "hourly"
                                                            anchors.fill: parent
                                                            spacing: 2
                                                            Repeater {
                                                                model: 24
                                                                delegate: G2Rect {
                                                                    required property int index
                                                                    width: 18
                                                                    height: 16
                                                                    radius: Theme.r(3)
                                                                    property real usage: Math.max(
                                                                        0,
                                                                        Math.min(1, Number((usageRow.entry.hours || [])[index] || 0) / 3600)
                                                                    )
                                                                    color: usage <= 0 ? Colors.surface2 : Colors.wallAccent
                                                                    opacity: usage <= 0 ? 0.25 : 0.2 + usage * 0.8
                                                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(350); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                                }
                                                            }
                                                        }
                                                        G2Rect {
                                                            visible: root.screenTimePeriod !== "hourly"
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            height: usageHover.hovered ? 9 : 7
                                                            radius: height / 2
                                                            color: Colors.surface2
                                                            Behavior on height { NumberAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            G2Rect {
                                                                width: parent.width * usageRow.shown * usageRow.prog
                                                                height: parent.height
                                                                radius: height / 2
                                                                color: Colors.wallAccent
                                                                opacity: usageRow.index === 0 ? 1 : 0.72
                                                            }
                                                        }
                                                    }

                                                    Text {
                                                        width: 40
                                                        height: parent.height
                                                        text: Number(usageRow.entry.share || 0) * 100 < 1 ? "<1%" : Math.round(Number(usageRow.entry.share || 0) * 100) + "%"
                                                        color: Colors.label2
                                                        opacity: 0.8
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                        horizontalAlignment: Text.AlignRight
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                    Text {
                                                        width: 60
                                                        height: parent.height
                                                        text: root.durationShort(usageRow.entry.total_seconds)
                                                        color: Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                        horizontalAlignment: Text.AlignRight
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                    Text {
                                                        width: 14
                                                        height: parent.height
                                                        text: usageRow.index === 0 ? "↑" : ""
                                                        color: Colors.wallAccent
                                                        font.family: Appearance.font
                                                        font.pixelSize: 14
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                }
                                            }
                                        }

                                        // empty state: a clock that keeps spinning while you wait
                                        Column {
                                            visible: (root.screenTimePeriodRows[root.screenTimePeriod] || []).length === 0
                                            width: parent.width
                                            spacing: 12
                                            Item { width: 1; height: 28 }
                                            MiniClock {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: 56
                                                height: 56
                                                spin: true
                                                tint: Colors.label2
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "App usage will appear as you use your desktop"
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                }
                            }

                            // Clear-data confirmation (inline, so it works inside a layer-shell window)
                            Item {
                                id: clearLayer
                                anchors.fill: parent
                                z: 50
                                opacity: root.confirmClear ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                G2Rect {
                                    anchors.fill: parent
                                    radius: Theme.r(22)
                                    color: Qt.rgba(0, 0, 0, 0.55)
                                    MouseArea { anchors.fill: parent; onClicked: root.confirmClear = false }
                                }

                                G2Rect {
                                    anchors.centerIn: parent
                                    width: 340
                                    height: clearCol.implicitHeight + 40
                                    radius: Theme.r(22)
                                    color: Colors.bg
                                    border.width: Preferences.bw(1)
                                    border.color: Colors.hairline
                                    scale: root.confirmClear ? 1 : 0.94
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    MouseArea { anchors.fill: parent }

                                    Column {
                                        id: clearCol
                                        x: 20
                                        y: 20
                                        width: parent.width - 40
                                        spacing: 12

                                        Text {
                                            text: "Clear Screen Time data?"
                                            color: Colors.fg
                                            font.family: Appearance.font
                                            font.pixelSize: 14
                                            font.bold: true
                                        }
                                        Text {
                                            width: parent.width
                                            text: "This permanently removes the saved app-usage and display-awake history and restarts the tracker from zero. Your tasks, profile and other settings stay untouched."
                                            color: Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                        }
                                        Item {
                                            width: parent.width
                                            height: 34

                                            Row {
                                                anchors.right: parent.right
                                                spacing: 8

                                                G2Rect {
                                                    width: 84
                                                    height: 34
                                                    radius: Theme.r(16)
                                                    color: keepArea.containsMouse ? Qt.lighter(Colors.surface2, 1.25) : Colors.surface2
                                                    scale: keepArea.pressed ? 0.94 : 1
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "Cancel"
                                                        color: Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                    }
                                                    MouseArea {
                                                        id: keepArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: root.confirmClear = false
                                                    }
                                                }
                                                G2Rect {
                                                    width: 84
                                                    height: 34
                                                    radius: Theme.r(16)
                                                    color: Colors.wallAccent
                                                    scale: wipeArea.pressed ? 0.94 : 1
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "Clear"
                                                        color: Colors.bg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                    }
                                                    MouseArea {
                                                        id: wipeArea
                                                        anchors.fill: parent
                                                        onClicked: root.clearScreenTime()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                        }

                        // PROFILE TAB: dashboard (profile, quick settings, sliders, gauges, now playing)
                        Page {
                            id: profilePage
                            index: 4
                            currentPage: root.page

                            // staggered entrance when the page becomes active
                            property real profileReveal: active ? 1 : 0
                            Behavior on profileReveal {
                                NumberAnimation {
                                    duration: Motion.panel(active ? 620 : 180)
                                    easing.type: Easing.BezierSpline; easing.bezierCurve: active ? Motion.decel : Motion.accel
                                }
                            }

                            // dims the page while the banner takes its walk
                            Rectangle {
                                z: 29
                                anchors.fill: parent
                                color: Colors.bg
                                opacity: 0.8 * root.bannerT
                                visible: root.bannerT > 0.01
                            }

                            // ASCII banner. Click it (or use Edit profile) to paste your own art.
                            Item {
                                id: asciiBanner
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: root.profileAscii.length > 0 ? 58 : 0
                                z: root.bannerT > 0.01 ? 30 : 0
                                transform: Translate { y: -root.bannerT * (asciiBanner.parent.height / 2 - asciiBanner.height) }
                                clip: true
                                opacity: 0.4 + 0.6 * profilePage.profileReveal
                                scale: (0.92 + 0.08 * profilePage.profileReveal) * (1 + 0.25 * root.bannerT)
                                transformOrigin: Item.Bottom
                                Behavior on height { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(400); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                Behavior on scale { NumberAnimation { duration: Motion.panel(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                // Hidden copy at a fixed size, used to work out how far the art can scale up.
                                Text {
                                    id: asciiMeasure
                                    visible: false
                                    text: root.profileAscii
                                    textFormat: Text.PlainText
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                    lineHeight: 0.92
                                    lineHeightMode: Text.ProportionalHeight
                                }

                                Text {
                                    id: asciiArt
                                    anchors.centerIn: parent
                                    text: root.profileAscii
                                    textFormat: Text.PlainText
                                    color: asciiHover.containsMouse ? Colors.wallAccent : Colors.label2
                                    opacity: asciiHover.containsMouse ? 1 : 0.65
                                    scale: asciiHover.containsMouse ? 1.04 : 1
                                    Behavior on color { ColorAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    font.family: "monospace"
                                    font.pixelSize: Math.max(4, Math.min(30, Math.floor(12 * Math.min(
                                        (asciiBanner.width - 8) / Math.max(1, asciiMeasure.implicitWidth),
                                        50 / Math.max(1, asciiMeasure.implicitHeight)))))
                                    lineHeight: 0.92
                                    lineHeightMode: Text.ProportionalHeight
                                }

                                MouseArea {
                                    id: asciiHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.bannerTap()
                                }
                            }

                            // ---------------------------------------------------------- left column
                            Column {
                                id: leftCol
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: asciiBanner.top
                                anchors.bottomMargin: Math.min(10, asciiBanner.height)
                                width: Math.round(parent.width * 0.54)
                                spacing: 14
                                opacity: profilePage.profileReveal
                                transform: Translate {
                                    y: (1 - profilePage.profileReveal) * 22
                                    Behavior on y { NumberAnimation { duration: Motion.panel(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                }
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                // Profile card
                                G2Rect {
                                    id: profileCard
                                    width: parent.width
                                    height: 112
                                    radius: Theme.r(22)
                                    color: profileHover.hovered ? Qt.lighter(Colors.fill2, 1.12) : Colors.fill2
                                    scale: profileHover.hovered ? 1.015 : 1
                                    Behavior on color { ColorAnimation { duration: Motion.panel(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    HoverHandler { id: profileHover }

                                    Item {
                                        id: avatar
                                        x: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 80
                                        height: 80
                                        scale: avatarHover.hovered ? 1.1 : 1
                                        rotation: avatarHover.hovered ? 6 : 0
                                        Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        Behavior on rotation { NumberAnimation { duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        HoverHandler { id: avatarHover }
                                        TapHandler { onTapped: avFlip.restart() }
                                        transform: Rotation { id: avRot; origin.x: 40; origin.y: 40; axis { x: 0; y: 1; z: 0 } angle: 0 }
                                        NumberAnimation { id: avFlip; target: avRot; property: "angle"; from: 0; to: 360; duration: Motion.panel(650); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

                                        // breathing outer ring
                                        G2Rect {
                                            anchors.centerIn: parent
                                            width: parent.width + (avatarHover.hovered ? 14 : 6)
                                            height: width
                                            radius: Theme.circle(width)
                                            color: "transparent"
                                            border.width: Preferences.bw(2)
                                            border.color: Colors.wallAccent
                                            opacity: avatarHover.hovered ? 0.7 : 0.25
                                            Behavior on width { NumberAnimation { duration: Motion.panel(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                            SequentialAnimation on scale {
                                                running: avatarHover.hovered
                                                loops: Animation.Infinite
                                                NumberAnimation { to: 1.06; duration: Motion.panel(900); easing.type: Easing.InOutSine }
                                                NumberAnimation { to: 1.0; duration: Motion.panel(900); easing.type: Easing.InOutSine }
                                                onStopped: parent.scale = 1
                                            }
                                        }

                                        G2Rect {
                                            id: avatarMask
                                            anchors.fill: parent
                                            anchors.margins: 5
                                            radius: Theme.circle(width)
                                            visible: false
                                            layer.enabled: true
                                        }
                                        G2Rect {
                                            anchors.fill: parent
                                            anchors.margins: 5
                                            radius: Theme.circle(width)
                                            color: Colors.surface2
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            text: root.profileName.length ? root.profileName.charAt(0).toUpperCase() : "☺"
                                            color: Colors.wallAccent
                                            font.family: Appearance.font
                                            font.pixelSize: 38
                                            opacity: avatarImg.status === Image.Ready ? 0 : 1
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        Image {
                                            id: avatarImg
                                            anchors.fill: parent
                                            anchors.margins: 5
                                            source: root.avatarSource()
                                            sourceSize: Qt.size(160, 160)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            visible: false
                                        }
                                        MultiEffect {
                                            anchors.fill: parent
                                            anchors.margins: 5
                                            source: avatarImg
                                            maskEnabled: true
                                            maskSource: avatarMask
                                            opacity: avatarImg.status === Image.Ready ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        G2Rect {
                                            anchors.fill: parent
                                            radius: Theme.circle(width)
                                            color: "transparent"
                                            border.width: Preferences.bw(2)
                                            border.color: Colors.wallAccent
                                        }
                                    }

                                    Column {
                                        x: 116
                                        anchors.top: parent.top
                                        anchors.topMargin: 18
                                        width: parent.width - 116 - 20
                                        spacing: 5

                                        Text {
                                            id: profileNameText
                                            width: parent.width
                                            text: root.profileName.length ? root.profileName : "Your name"
                                            color: root.profileName.length ? Colors.fg : Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 19
                                            font.bold: true
                                            elide: Text.ElideRight
                                            scale: profileHover.hovered ? 1.03 : 1
                                            Behavior on scale { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                            onTextChanged: namePop.restart()
                                            SequentialAnimation {
                                                id: namePop
                                                NumberAnimation { target: profileNameText; property: "opacity"; to: 0.3; duration: Motion.panel(60) }
                                                NumberAnimation { target: profileNameText; property: "opacity"; to: 1; duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: (root.profileHandle.length ? root.profileHandle + "  ·  " : "")
                                                + (root.sysUptime > 0 ? root.uptimeLong(root.sysUptime) : "")
                                            color: profileHover.hovered ? Colors.wallAccent : Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Behavior on color { ColorAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                        }
                                        Text {
                                            width: parent.width - 178
                                            visible: root.profileBio.length > 0
                                            text: root.profileBio
                                            color: Colors.label2
                                            opacity: 0.8
                                            font.family: Appearance.font
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Row {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 16
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 12
                                        spacing: 8

                                        RoundAction { glyph: "󰒓"; onClicked: root.openSettings() }
                                        RoundAction { glyph: "󰏫"; onClicked: root.beginEdit() }
                                        RoundAction { glyph: "󰂚"; onClicked: root.openNotifications() }
                                        RoundAction { glyph: "󰌾"; onClicked: root.lockScreen() }
                                        RoundAction { glyph: "󰐥"; onClicked: root.openPowerMenu() }
                                    }
                                }

                                // Quick settings
                                G2Rect {
                                    id: quickCard
                                    width: parent.width
                                    height: parent.height - 112 - 100 - 28
                                    radius: Theme.r(22)
                                    color: Colors.fill2

                                    Item {
                                        x: 20
                                        y: 12
                                        width: parent.width - 40
                                        height: 14

                                        Text {
                                            anchors.left: parent.left
                                            text: "Quick Settings"
                                            color: Colors.label2
                                            font.family: Appearance.font
                                            font.pixelSize: 11
                                            font.letterSpacing: 0.8
                                        }
                                        Text {
                                            anchors.right: parent.right
                                            text: root.quickHint
                                            color: Colors.wallAccent
                                            font.family: Appearance.font
                                            font.pixelSize: 10
                                        }
                                    }

                                    Grid {
                                        x: 20
                                        y: 34
                                        columns: 4
                                        columnSpacing: (quickCard.width - 40 - 4 * 44) / 3
                                        rowSpacing: 10

                                        QuickTile {
                                            glyph: root.quickWifi ? "󰖩" : "󰖪"
                                            active: root.quickWifi
                                            hasDouble: true
                                            onClicked: root.quickToggle("wifi")
                                            onDoubleClicked: root.openConnection("wifi")
                                            onHoveredChanged: root.quickHint = hovered
                                                ? "Wi-Fi " + (root.quickWifi ? "on" : "off") + " · double-click for networks" : ""
                                        }
                                        QuickTile {
                                            glyph: root.quickBluetooth ? "󰂯" : "󰂲"
                                            active: root.quickBluetooth
                                            hasDouble: true
                                            onClicked: root.quickToggle("bluetooth")
                                            onDoubleClicked: root.openConnection("bluetooth")
                                            onHoveredChanged: root.quickHint = hovered
                                                ? "Bluetooth " + (root.quickBluetooth ? "on" : "off") + " · double-click for devices" : ""
                                        }
                                        QuickTile {
                                            id: airTile
                                            glyph: "󰀝"
                                            active: root.quickAirplane
                                            launched: root.planeT > 0 && root.planeT < 1
                                            onClicked: root.quickToggle("airplane")
                                            onHoveredChanged: root.quickHint = hovered ? "Airplane mode " + (root.quickAirplane ? "on" : "off") : ""
                                        }
                                        QuickTile {
                                            glyph: root.eyeProtection ? "󰈈" : "󰈉"
                                            active: root.eyeProtection
                                            onClicked: root.setEye(!root.eyeProtection)
                                            onRightClicked: root.setEyeLevel((root.eyeLevel + 1) % 3)
                                            onHoveredChanged: root.quickHint = hovered
                                                ? (root.eyeProtection
                                                    ? "Eye protection · " + root.eyeNames[root.eyeLevel] + " " + root.eyeTemps[root.eyeLevel] + "K · right-click to change"
                                                    : "Eye protection off")
                                                : ""
                                        }
                                        QuickTile {
                                            glyph: root.quickMicOn ? "󰍬" : "󰍭"
                                            active: root.quickMicOn
                                            onClicked: root.quickToggle("mic")
                                            onHoveredChanged: root.quickHint = hovered ? "Microphone " + (root.quickMicOn ? "on" : "muted") : ""
                                        }
                                        QuickTile {
                                            glyph: "󰌪"
                                            active: root.quickPowerSaver
                                            onClicked: root.quickToggle("powersaver")
                                            onHoveredChanged: root.quickHint = hovered ? "Power saver " + (root.quickPowerSaver ? "on" : "off") : ""
                                        }
                                        QuickTile {
                                            glyph: "󰆞"
                                            onClicked: root.screenshot("region")
                                            onHoveredChanged: root.quickHint = hovered ? "Screenshot · select an area" : ""
                                        }
                                        QuickTile {
                                            glyph: "󰊓"
                                            onClicked: root.screenshot("fullscreen")
                                            onHoveredChanged: root.quickHint = hovered ? "Screenshot · whole screen" : ""
                                        }
                                    }

                                    Rectangle {
                                        x: 20
                                        y: 140
                                        width: parent.width - 40
                                        height: 1
                                        color: Colors.hairline
                                        opacity: 0.5
                                    }

                                    // Connected devices (Bluetooth and wired)
                                    Item {
                                        x: 20
                                        y: 148
                                        width: parent.width - 40
                                        height: 36

                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8

                                            Repeater {
                                                model: deviceModel
                                                delegate: G2Rect {
                                                    id: chip
                                                    required property var modelData
                                                    height: 36
                                                    width: chipRow.implicitWidth + 26
                                                    radius: Theme.r(16)
                                                    color: Colors.surface2

                                                    NumberAnimation on opacity { from: 0; to: 1; duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
                                                    NumberAnimation on scale { from: 0.85; to: 1; duration: Motion.panel(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }

                                                    Row {
                                                        id: chipRow
                                                        anchors.centerIn: parent
                                                        spacing: 8

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: root.deviceGlyph(chip.modelData.icon)
                                                            color: Colors.wallAccent
                                                            font.pixelSize: 15
                                                        }
                                                        Column {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            spacing: 0

                                                            Text {
                                                                text: chip.modelData.name
                                                                width: Math.min(implicitWidth, 120)
                                                                elide: Text.ElideRight
                                                                color: Colors.fg
                                                                font.family: Appearance.font
                                                                font.pixelSize: 11
                                                            }
                                                            Text {
                                                                text: chip.modelData.kind === "wired"
                                                                    ? "Wired"
                                                                    : (chip.modelData.battery >= 0
                                                                        ? "Bluetooth · " + chip.modelData.battery + "%"
                                                                        : "Bluetooth")
                                                                color: Colors.label2
                                                                font.family: Appearance.font
                                                                font.pixelSize: 10
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Text {
                                                visible: root.connectedDevices.length === 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "No Bluetooth or wired devices connected"
                                                color: Colors.label2
                                                font.family: Appearance.font
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                }

                                // Brightness and volume
                                G2Rect {
                                    width: parent.width
                                    height: 100
                                    radius: Theme.r(22)
                                    color: Colors.fill2

                                    Column {
                                        anchors.fill: parent
                                        anchors.leftMargin: 20
                                        anchors.rightMargin: 20
                                        anchors.topMargin: 10
                                        anchors.bottomMargin: 10
                                        spacing: 8

                                        ControlSlider {
                                            width: parent.width
                                            glyph: "󰃟"
                                            value: root.brightness
                                            available: root.brightnessAvailable
                                            onCommit: v => root.setBrightness(v)
                                        }
                                        ControlSlider {
                                            width: parent.width
                                            glyph: "󰕾"
                                            altGlyph: "󰝟"
                                            showAlt: root.muted
                                            value: root.volume
                                            onCommit: v => root.setVolume(v)
                                            onIconClicked: root.toggleMute()
                                        }
                                    }
                                }
                            }

                            // --------------------------------------------------------- right column
                            Column {
                                id: rightCol
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: asciiBanner.top
                                anchors.bottomMargin: Math.min(10, asciiBanner.height)
                                width: parent.width - leftCol.width - 16
                                spacing: 12
                                opacity: profilePage.profileReveal
                                transform: Translate {
                                    y: (1 - profilePage.profileReveal) * 28
                                    Behavior on y { NumberAnimation { duration: Motion.panel(520); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                }
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                Grid {
                                    columns: 3
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    readonly property real cardW: (rightCol.width - 20) / 3

                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: "󰻠"
                                        label: "CPU"
                                        history: root.cpuHist
                                        onClicked: root.eggFlash("blame electron")
                                        value: root.sysCpu / 100
                                        detail: "load " + root.sysLoad.toFixed(2)
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.0))
                                    }
                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: "󰢮"
                                        label: "GPU"
                                        history: []
                                        onClicked: root.eggFlash("pixels go brr")
                                        value: root.sysGpu >= 0 ? Math.min(1, root.sysGpu / 100) : 0
                                        valueText: root.sysGpu >= 0 ? Math.round(root.sysGpu) + "%" : "N/A"
                                        detail: root.sysGpuName !== "" ? root.sysGpuName : "Not available"
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.08))
                                    }
                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: "󰋊"
                                        label: "STORAGE"
                                        history: root.diskHist
                                        onClicked: root.eggFlash("have you tried deleting node_modules?")
                                        value: root.sysDiskUsed / Math.max(1, root.sysDiskTotal)
                                        detail: root.bytesText(root.sysDiskTotal - root.sysDiskUsed) + " free"
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.16))
                                    }
                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: "󰛳"
                                        label: "NETWORK"
                                        history: []
                                        onClicked: root.eggFlash("packets in flight")
                                        value: root.sysNetRx >= 0 ? Math.min(1, root.sysNetRx / (8 * 1024 * 1024)) : 0
                                        valueText: root.sysNetRx >= 0 ? root.bytesText(root.sysNetRx) + "/s" : "N/A"
                                        detail: root.sysNetTx >= 0 ? "↑ " + root.bytesText(root.sysNetTx) + "/s" : (root.sysNetIface || "No link")
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.24))
                                    }
                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: "󰍛"
                                        label: "MEMORY"
                                        history: root.memHist
                                        onClicked: root.eggFlash("chrome has entered the chat")
                                        value: root.sysMemUsed / Math.max(1, root.sysMemTotal)
                                        detail: (root.sysMemUsed / 1073741824).toFixed(1) + " / " + root.bytesText(root.sysMemTotal)
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.32))
                                    }
                                    RingCard {
                                        width: parent.cardW
                                        height: 118
                                        glyph: root.sysCharging ? "󰂄" : "󰁹"
                                        label: "BATTERY"
                                        history: []
                                        onClicked: root.eggFlash(root.sysCharging ? "charging up" : "on battery")
                                        value: root.sysBattery >= 0 ? Math.min(1, root.sysBattery / 100) : 0
                                        valueText: root.sysBattery >= 0 ? root.sysBattery + "%" : "N/A"
                                        detail: root.sysBattery >= 0 ? (root.sysCharging ? "Charging" : "On battery") : (root.sysTemp >= 0 ? "Temp " + Math.round(root.sysTemp) + "°C" : "No battery")
                                        entrance: Math.max(0, Math.min(1, profilePage.profileReveal * 1.6 - 0.40))
                                    }
                                }

                                // Now playing
                                G2Rect {
                                    id: nowPlayingCard
                                    width: parent.width
                                    height: Math.max(120, parent.height - 118 * 2 - 10 * 2)
                                    radius: Theme.r(22)
                                    color: Colors.fill2
                                    scale: nowHover.hovered ? 1.02 : 1
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    HoverHandler { id: nowHover }

                                    RoundedImage {
                                        anchors.fill: parent
                                        radius: Theme.r(22)
                                        source: root.artUrl
                                        scale: root.playbackStatus === "Playing" && nowHover.hovered ? 1.06 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Motion.panel(800); easing.type: Easing.InOutSine } }
                                    }
                                    G2Rect {
                                        anchors.fill: parent
                                        radius: Theme.r(22)
                                        color: Qt.alpha(Colors.bg, nowHover.hovered ? 0.55 : 0.66)
                                        Behavior on color { ColorAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    }

                                    Text {
                                        x: 20
                                        y: 18
                                        text: "Now Playing"
                                        color: nowHover.hovered ? Colors.wallAccent : Colors.label2
                                        font.family: Appearance.font
                                        font.pixelSize: 11
                                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    }

                                    Column {
                                        x: 20
                                        y: 40
                                        width: parent.width - 40
                                        spacing: 6
                                        opacity: root.trackReveal
                                        transform: Translate { x: (1 - root.trackReveal) * 14 }

                                        Text {
                                            width: parent.width
                                            text: root.trackTitle
                                            color: Colors.wallAccent
                                            font.family: Appearance.font
                                            font.pixelSize: 22
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width
                                            text: root.trackArtist
                                            color: Colors.fg
                                            font.family: Appearance.font
                                            font.pixelSize: 15
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Item {
                                        x: 20
                                        y: parent.height - 84
                                        width: parent.width - 40
                                        height: 8

                                        G2Rect {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width
                                            height: 3
                                            radius: Theme.r(2)
                                            color: Colors.surface2
                                            opacity: 0.8
                                        }
                                        G2Rect {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: root.trackDuration > 0
                                                ? parent.width * Math.max(0, Math.min(1, root.trackPosition / root.trackDuration))
                                                : 0
                                            height: 3
                                            radius: Theme.r(2)
                                            color: Colors.wallAccent
                                        }
                                    }

                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: parent.height - 62
                                        spacing: 30

                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            glyph: "󰒮"
                                            size: 22
                                            tint: Colors.fg
                                            onClicked: previousTrack.running = true
                                        }
                                        G2Rect {
                                            width: 46
                                            height: 46
                                            radius: Theme.r(22)
                                            color: Colors.wallAccent

                                            IconButton {
                                                anchors.centerIn: parent
                                                glyph: "󰐊"
                                                altGlyph: "󰏤"
                                                size: 22
                                                showAlt: root.playbackStatus === "Playing"
                                                tint: Colors.bg
                                                onClicked: {
                                                    playPause.running = true
                                                    root.playbackStatus = root.playbackStatus === "Playing" ? "Paused" : "Playing"
                                                }
                                            }
                                        }
                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            glyph: "󰒭"
                                            size: 22
                                            tint: Colors.fg
                                            onClicked: nextTrack.running = true
                                        }
                                    }
                                }
                            }

                            // ------------------------------------------------------ edit profile layer
                            Item {
                                id: editorLayer
                                anchors.fill: parent
                                z: 50
                                opacity: root.profileEditing ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                onVisibleChanged: if (visible && root.profileEditing) nameField.forceActiveFocus()

                                G2Rect {
                                    anchors.fill: parent
                                    radius: Theme.r(22)
                                    color: Qt.rgba(0, 0, 0, 0.55)
                                    MouseArea { anchors.fill: parent; onClicked: root.cancelEdit() }
                                }

                                G2Rect {
                                    id: editorCard
                                    anchors.centerIn: parent
                                    width: Math.min(760, parent.width - 24)
                                    height: editorBody.implicitHeight + 40
                                    radius: Theme.r(22)
                                    color: Colors.bg
                                    border.width: Preferences.bw(1)
                                    border.color: Colors.hairline
                                    scale: root.profileEditing ? 1 : 0.94
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    MouseArea { anchors.fill: parent }

                                    Column {
                                        id: editorBody
                                        x: 20
                                        y: 20
                                        width: parent.width - 40
                                        spacing: 14

                                        Text {
                                            text: "Edit profile"
                                            color: Colors.fg
                                            font.family: Appearance.font
                                            font.pixelSize: 14
                                            font.bold: true
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: 22

                                            Column {
                                                id: fieldsCol
                                                width: 300
                                                spacing: 10

                                                ProfileField {
                                                    id: nameField
                                                    width: parent.width
                                                    height: 46
                                                    editing: true
                                                    font.pixelSize: 18
                                                    placeholderText: "Your name"
                                                    text: root.profileName
                                                    onAccepted: handleField.forceActiveFocus()
                                                }
                                                ProfileField {
                                                    id: handleField
                                                    width: parent.width
                                                    height: 38
                                                    editing: true
                                                    textTint: Colors.wallAccent
                                                    font.pixelSize: 12
                                                    placeholderText: "@handle"
                                                    text: root.profileHandle
                                                    onAccepted: bioField.forceActiveFocus()
                                                }
                                                ProfileBio {
                                                    id: bioField
                                                    width: parent.width
                                                    height: 76
                                                    editing: true
                                                    placeholderText: "A line about you"
                                                    text: root.profileBio
                                                }
                                                ProfileField {
                                                    id: avatarField
                                                    width: parent.width
                                                    height: 38
                                                    editing: true
                                                    font.pixelSize: 11
                                                    placeholderText: "Avatar path  (e.g. ~/Pictures/me.png)"
                                                    text: root.profileAvatar
                                                }
                                            }

                                            Column {
                                                id: asciiCol
                                                width: parent.width - fieldsCol.width - 22
                                                spacing: 8

                                                Item {
                                                    width: parent.width
                                                    height: 20

                                                    Text {
                                                        anchors.left: parent.left
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "ASCII BANNER"
                                                        color: Colors.label2
                                                        font.family: Appearance.font
                                                        font.pixelSize: 10
                                                        font.letterSpacing: 1.4
                                                    }

                                                    Row {
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 14

                                                        Text {
                                                            text: "Reset"
                                                            color: resetAsciiArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 11
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            MouseArea {
                                                                id: resetAsciiArea
                                                                anchors.fill: parent
                                                                anchors.margins: -4
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: asciiField.text = root.defaultAscii
                                                            }
                                                        }
                                                        Text {
                                                            text: "Clear"
                                                            color: clearAsciiArea.containsMouse ? Colors.wallAccent : Colors.label2
                                                            font.family: Appearance.font
                                                            font.pixelSize: 11
                                                            Behavior on color { ColorAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                            MouseArea {
                                                                id: clearAsciiArea
                                                                anchors.fill: parent
                                                                anchors.margins: -4
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: asciiField.text = ""
                                                            }
                                                        }
                                                    }
                                                }

                                                G2Rect {
                                                    width: parent.width
                                                    height: 214
                                                    radius: Theme.r(16)
                                                    color: Colors.fill2
                                                    border.width: Preferences.bw(asciiField.activeFocus ? 1 : 0)
                                                    border.color: Colors.wallAccent
                                                    Behavior on border.width { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                    ScrollView {
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        clip: true

                                                        TextArea {
                                                            id: asciiField
                                                            text: root.profileAscii
                                                            textFormat: TextEdit.PlainText
                                                            wrapMode: TextEdit.NoWrap
                                                            selectByMouse: true
                                                            color: Colors.fg
                                                            placeholderText: "Paste or type your ASCII art here"
                                                            placeholderTextColor: Colors.label2
                                                            font.family: "monospace"
                                                            font.pixelSize: 11
                                                            background: Item {}
                                                        }
                                                    }
                                                }

                                                Text {
                                                    width: parent.width
                                                    text: "Shown above the dashboard and scaled to fit. Leave empty to hide the banner."
                                                    color: Colors.label2
                                                    font.family: Appearance.font
                                                    font.pixelSize: 10
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                        }

                                        Item {
                                            width: parent.width
                                            height: 34

                                            Row {
                                                anchors.right: parent.right
                                                spacing: 8

                                                G2Rect {
                                                    width: 84
                                                    height: 34
                                                    radius: Theme.r(16)
                                                    color: cancelArea.containsMouse ? Qt.lighter(Colors.surface2, 1.25) : Colors.surface2
                                                    scale: cancelArea.pressed ? 0.94 : 1
                                                    Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "Cancel"
                                                        color: Colors.fg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                    }
                                                    MouseArea {
                                                        id: cancelArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: root.cancelEdit()
                                                    }
                                                }
                                                G2Rect {
                                                    width: 84
                                                    height: 34
                                                    radius: Theme.r(16)
                                                    color: Colors.wallAccent
                                                    scale: saveArea.pressed ? 0.94 : 1
                                                    Behavior on scale { NumberAnimation { duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "Save"
                                                        color: Colors.bg
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                    }
                                                    MouseArea {
                                                        id: saveArea
                                                        anchors.fill: parent
                                                        onClicked: root.commitEdit()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // WEATHER TAB: clear-glass card (WeatherCard.qml): temperature, hi/lo chips, 7-day strip, stats
                        Page {
                            id: weatherPage
                            index: 5
                            currentPage: root.page

                            WeatherCard {
                                anchors.fill: parent
                                stats: true
                                animate: root.opened && weatherPage.active
                                onEgg: text => root.eggFlash(text)
                            }
                        }

                        // WORKSPACES TAB: window previews — drag a window onto another workspace
                        Page {
                            index: 6
                            currentPage: root.page

                            Item {
                                id: wsPage
                                anchors.fill: parent

                                Item {
                                    id: wsTitle
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    width: 1
                                    height: 1
                                    visible: false
                                }

                                Flickable {
                                    id: workspaceFlick
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    contentWidth: width
                                    contentHeight: Math.max(height, workspaceGrid.implicitHeight)
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    interactive: root.dragAddr === ""

                                    ScrollBar.vertical: ScrollBar {
                                        policy: ScrollBar.AlwaysOff
                                    }

                                    Grid {
                                        id: workspaceGrid
                                        width: workspaceFlick.width
                                        columns: 5
                                        columnSpacing: 5
                                        rowSpacing: 5
                                        y: 0

                                        Repeater {
                                            model: wsModel

                                            delegate: Item {
                                                id: workspaceCard
                                                required property var modelData
                                                required property int index
                                                readonly property int workspaceId: Number(modelData.id)
                                                readonly property bool isActive: workspaceId === root.activeWorkspaceId
                                                readonly property bool grabbing: root.grabAddr !== ""
                                                readonly property bool isDropTarget: (root.dropWs === workspaceId && root.dragAddr !== "" && root.dragFromWs !== workspaceId)
                                                    || (grabbing && cardHover.hovered && root.grabFromWs !== workspaceId)
                                                readonly property bool canReceive: (grabbing && root.grabFromWs !== workspaceId)
                                                    || (root.dragAddr !== "" && root.dragFromWs !== workspaceId)
                                                readonly property var clients: root.windowsForWorkspace(workspaceId)
                                                readonly property var tops: root.toplevelsForWorkspace(workspaceId)
                                                readonly property var tiles: root.layoutPreview(clients, plate.width - 8, plate.height - 8)
                                                readonly property bool hovered: cardHover.hovered
                                                readonly property bool empty: clients.length === 0
                                                readonly property int rowsN: Math.max(1, Math.ceil(root.wsSlots.length / 5))
                                                property real enter: Math.max(0, Math.min(1, root.wsWave * 2.4 - index * 0.12))
                                                property real lift: 0
                                                property real pulse: 0

                                                // equal tiles filling the compact bar (5 cols × rows)
                                                width: (workspaceGrid.width - 5 * 4) / 5
                                                height: (workspaceFlick.height - 5 * Math.max(0, rowsN - 1)) / rowsN
                                                opacity: enter
                                                transform: Translate { y: (1 - workspaceCard.enter) * 20 + workspaceCard.lift }
                                                onHoveredChanged: lift = hovered && root.dragAddr === "" ? -3 : 0
                                                Behavior on lift { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                scale: cardMouse.pressed && root.dragAddr === "" ? 0.97 : (isDropTarget ? 1.05 : (hovered ? 1.02 : 1))
                                                Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                                                SequentialAnimation {
                                                    running: (workspaceCard.isActive || workspaceCard.canReceive) && root.opened && root.page === 6
                                                    loops: Animation.Infinite
                                                    NumberAnimation { target: workspaceCard; property: "pulse"; to: 1; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                    NumberAnimation { target: workspaceCard; property: "pulse"; to: 0; duration: Motion.panel(1000); easing.type: Easing.InOutSine }
                                                }

                                                G2ClipRect {
                                                    id: plate
                                                    anchors.fill: parent
                                                    radius: Theme.r(12)
                                                    color: "transparent"
                                                    antialiasing: true
                                                    border.width: Preferences.bw(0)

                                                    // big faded number
                                                    Text {
                                                        anchors.centerIn: parent
                                                        z: 40
                                                        text: String(workspaceCard.workspaceId)
                                                        color: "#ffffff"
                                                        opacity: workspaceCard.isActive ? 0.9 : 0.55
                                                        font.family: Appearance.font
                                                        font.pixelSize: Math.max(22, Math.min(40, parent.height * 0.38))
                                                        font.weight: Font.DemiBold
                                                        Behavior on opacity { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                    }

                                                    Text {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottom: parent.bottom
                                                        anchors.bottomMargin: 7
                                                        z: 42
                                                        visible: workspaceCard.isDropTarget
                                                        text: "Move here"
                                                        color: "#ffffff"
                                                        font.family: Appearance.font
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                    }

                                                    HoverHandler { id: cardHover }

                                                    MouseArea {
                                                        id: cardMouse
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        enabled: root.dragAddr === ""
                                                        onClicked: {
                                                            if (root.grabAddr !== "") root.moveGrabbed(workspaceCard.workspaceId)
                                                            else root.goToWorkspace(workspaceCard.workspaceId)
                                                        }
                                                    }

                                                    // the real windows of this workspace, small and live
                                                    Item {
                                                        anchors.fill: parent
                                                        anchors.margins: 5
                                                        z: 10
                                                        visible: !workspaceCard.empty

                                                        Repeater {
                                                            model: workspaceCard.tiles

                                                            delegate: Item {
                                                                id: plane
                                                                required property var modelData
                                                                required property int index
                                                                x: modelData.x
                                                                y: modelData.y
                                                                width: modelData.w
                                                                height: modelData.h
                                                                readonly property string addr: {
                                                                    const a = modelData.win && modelData.win.address
                                                                    return a ? root.normalizeAddr(a) : ""
                                                                }
                                                                readonly property string title: {
                                                                    const w = modelData.win || {}
                                                                    const t = w.title || w.class || w.initialClass || ""
                                                                    return String(t).length > 34 ? String(t).slice(0, 32) + "…" : String(t)
                                                                }
                                                                readonly property bool grabbed: root.grabAddr !== "" && root.normalizeAddr(root.grabAddr) === plane.addr
                                                                readonly property bool dragging: root.dragAddr !== "" && root.normalizeAddr(root.dragAddr) === plane.addr
                                                                opacity: dragging ? 0.15 : (index === 0 ? 1 : Math.max(0.6, 0.92 - index * 0.12))
                                                                Behavior on opacity { NumberAnimation { duration: Motion.panel(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                                z: grabbed ? 100 : 20 - index
                                                                scale: grabbed ? 1.1 : (tileArea.containsMouse && root.dragAddr === "" ? 1.05 : 1)
                                                                Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                                                readonly property var toplevel: {
                                                                    const tops = workspaceCard.tops
                                                                    if (plane.addr) {
                                                                        if (tops) {
                                                                            for (let i = 0; i < tops.length; i++) {
                                                                                const c = tops[i].lastIpcObject
                                                                                if (c && root.normalizeAddr(c.address) === plane.addr) return tops[i]
                                                                            }
                                                                        }
                                                                        // Fallback: match the window by address across every toplevel, even if
                                                                        // its cached workspace id is stale or missing.
                                                                        const direct = root.toplevelByAddress(plane.addr)
                                                                        if (direct) return direct
                                                                    }
                                                                    return (tops && tops[modelData.index]) || null
                                                                }

                                                                Item {
                                                                    anchors.fill: parent
                                                                    layer.enabled: index === 0 || plane.grabbed
                                                                    layer.smooth: true
                                                                    layer.effect: MultiEffect {
                                                                        shadowEnabled: true
                                                                        shadowColor: Theme.cShadow
                                                                        shadowOpacity: plane.grabbed ? Surface.shadowOpacity : Surface.shadowOpacity * 0.7
                                                                        shadowBlur: BarSettings.shadowSize
                                                                        shadowHorizontalOffset: 1
                                                                        shadowVerticalOffset: BarSettings.shadowLength * 0.45
                                                                        autoPaddingEnabled: true
                                                                    }
                                                                    G2ClipRect {
                                                                        anchors.fill: parent
                                                                        radius: Theme.r(5)
                                                                        color: Colors.surface2
                                                                        antialiasing: true
                                                                        contentUnderBorder: true
                                                                        border.width: Preferences.bw(plane.grabbed ? 2 : 1)
                                                                        border.color: plane.grabbed ? Colors.wallAccent : Theme.alpha(Colors.fg, tileArea.containsMouse ? 0.5 : 0.14)

                                                                        ScreencopyView {
                                                                            anchors.fill: parent
                                                                            captureSource: plane.toplevel
                                                                                ? (plane.toplevel.wayland ? plane.toplevel.wayland : plane.toplevel)
                                                                                : null
                                                                            live: root.opened && root.page === 6
                                                                            constraintSize: Qt.size(
                                                                                Math.max(1, Math.round(plane.width * 1.5)),
                                                                                Math.max(1, Math.round(plane.height * 1.5)))
                                                                        }
                                                                        Rectangle {
                                                                            anchors.fill: parent
                                                                            gradient: Gradient {
                                                                                orientation: Gradient.Horizontal
                                                                                GradientStop { position: 0; color: Theme.alpha(Colors.fg, 0.06) }
                                                                                GradientStop { position: 0.4; color: "transparent" }
                                                                                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.14) }
                                                                            }
                                                                        }
                                                                    }
                                                                }

                                                                // picked-up window: pulsing outline
                                                                G2Rect {
                                                                    anchors.fill: parent
                                                                    anchors.margins: -3
                                                                    radius: Theme.r(8)
                                                                    color: "transparent"
                                                                    border.width: Preferences.bw(2)
                                                                    border.color: Colors.wallAccent
                                                                    visible: plane.grabbed
                                                                    opacity: 0.4 + 0.6 * workspaceCard.pulse
                                                                }

                                                                MouseArea {
                                                                    id: tileArea
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    preventStealing: true
                                                                    cursorShape: root.dragAddr !== "" ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                                                    property real pressX: 0
                                                                    property real pressY: 0
                                                                    property bool moved: false

                                                                    onContainsMouseChanged: root.wsHoverTitle = containsMouse && root.dragAddr === "" ? plane.title : ""

                                                                    onPressed: function(mouse) {
                                                                        pressX = mouse.x
                                                                        pressY = mouse.y
                                                                        moved = false
                                                                    }
                                                                    onPositionChanged: function(mouse) {
                                                                        if (!pressed) return
                                                                        if (!moved) {
                                                                            if (Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY) < 7) return
                                                                            moved = true
                                                                            tapTimer.stop()
                                                                            root.grabAddr = ""
                                                                            root.dragAddr = plane.addr
                                                                            root.dragTitle = plane.title
                                                                            root.dragFromWs = workspaceCard.workspaceId
                                                                            root.dropWs = workspaceCard.workspaceId
                                                                            root.dragToplevel = root.toplevelByAddress(plane.addr)
                                                                            root.wsHoverTitle = ""
                                                                        }
                                                                        const g = mapToItem(wsPage, mouse.x, mouse.y)
                                                                        root.dragX = g.x - 56
                                                                        root.dragY = g.y - 40
                                                                        const gg = mapToItem(workspaceGrid, mouse.x, mouse.y)
                                                                        let hit = -1
                                                                        for (let i = 0; i < workspaceGrid.children.length; i++) {
                                                                            const ch = workspaceGrid.children[i]
                                                                            if (!ch || ch.workspaceId === undefined) continue
                                                                            if (gg.x >= ch.x && gg.x <= ch.x + ch.width && gg.y >= ch.y && gg.y <= ch.y + ch.height) {
                                                                                hit = ch.workspaceId
                                                                                break
                                                                            }
                                                                        }
                                                                        root.dropWs = hit
                                                                    }
                                                                    onReleased: function(mouse) {
                                                                        if (!moved) return
                                                                        const target = root.dropWs
                                                                        const from = root.dragFromWs
                                                                        const addr = root.dragAddr
                                                                        const title = root.dragTitle
                                                                        root.clearIconDrag()
                                                                        if (target >= 1 && target !== from && addr !== "") {
                                                                            root.moveWindowToWorkspace(addr, target)
                                                                            root.wsToast = (title || "Window") + "  →  workspace " + target
                                                                            wsToastAnim.restart()
                                                                        }
                                                                    }
                                                                    onCanceled: if (moved) root.clearIconDrag()

                                                                    // single tap jumps to the window; a second tap within a moment picks it up instead
                                                                    onClicked: {
                                                                        if (moved) return
                                                                        if (root.grabAddr !== "") {
                                                                            if (!plane.grabbed) root.moveGrabbed(workspaceCard.workspaceId)
                                                                            return
                                                                        }
                                                                        tapTimer.restart()
                                                                    }
                                                                    onDoubleClicked: {
                                                                        tapTimer.stop()
                                                                        if (plane.grabbed) {
                                                                            root.grabAddr = ""
                                                                        } else {
                                                                            root.grabAddr = plane.addr
                                                                            root.grabTitle = plane.title
                                                                            root.grabFromWs = workspaceCard.workspaceId
                                                                        }
                                                                    }
                                                                    Timer { id: tapTimer; interval: 200; onTriggered: root.focusWindow(plane.addr) }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // "moved" confirmation
                                G2Rect {
                                    readonly property real appear: Math.min(1, root.wsToastT * 9)
                                    visible: root.wsToastT < 1 && root.wsToast !== ""
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 10 + (1 - appear) * 16
                                    z: 900
                                    width: toastText.implicitWidth + 32
                                    height: 34
                                    radius: Theme.r(16)
                                    color: Colors.wallAccent
                                    opacity: Math.min(appear, (1 - root.wsToastT) * 6)
                                    scale: 0.85 + 0.15 * appear
                                    Text {
                                        id: toastText
                                        anchors.centerIn: parent
                                        text: root.wsToast
                                        color: Colors.bg
                                        font.family: Appearance.font
                                        font.pixelSize: 12
                                    }
                                }

                                // floating card while dragging: lags behind the pointer on a spring and tilts with its speed
                                Item {
                                    id: paper
                                    visible: root.dragAddr !== ""
                                    x: root.dragX
                                    y: root.dragY
                                    property bool follow: false
                                    onVisibleChanged: {
                                        follow = false
                                        if (visible) followTimer.restart()
                                    }
                                    Timer { id: followTimer; interval: 70; onTriggered: paper.follow = true }
                                    Behavior on x { enabled: paper.follow; NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    Behavior on y { enabled: paper.follow; NumberAnimation { duration: Motion.panel(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    width: 112
                                    height: 80
                                    z: 1000
                                    scale: root.dragAddr !== "" ? 1.05 : 0.8
                                    Behavior on scale { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                    rotation: root.dragAddr !== "" ? Math.max(-16, Math.min(16, (root.dragX - paper.x) * 0.35)) : 0
                                    transformOrigin: Item.Center

                                    G2Rect {
                                        anchors.centerIn: parent
                                        width: parent.width + 18
                                        height: parent.height + 18
                                        radius: Theme.r(16)
                                        color: Theme.cShadow
                                        opacity: 0.4
                                    }

                                    G2ClipRect {
                                        anchors.fill: parent
                                        radius: Theme.r(10)
                                        color: Colors.surface2
                                        antialiasing: true
                                        contentUnderBorder: true
                                        border.width: Preferences.bw(2)
                                        border.color: root.dropWs >= 1 && root.dropWs !== root.dragFromWs ? Colors.wallAccent : Theme.alpha(Colors.fg, 0.22)

                                        ScreencopyView {
                                            anchors.fill: parent
                                            captureSource: root.dragToplevel && root.dragToplevel.wayland ? root.dragToplevel.wayland : null
                                            live: root.dragAddr !== ""
                                            constraintSize: Qt.size(180, 124)
                                        }
                                    }
                                }
                            }
                        }

                    }
                }
            }
        }
        }
    }
}
