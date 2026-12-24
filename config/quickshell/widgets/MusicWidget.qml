import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

// Standalone "now playing" panel. Spawns dynamically depending on the bar position:
//   qs ipc call musicwidget toggle
//
// Features
//   scroll album art = volume · right-click art = mute · hover seek bar = time preview
//   click the right-hand time = toggle total / remaining · long titles scroll (marquee)
//   double-click the title = copy "Artist — Title" (needs wl-copy)
//   keys: space play/pause · ←/→ prev/next · ↑/↓ volume · M mute · , / . seek ∓10s · esc close

Scope {
    id: root

    // ── Hand-off with the other panels (PanelSwitcher + MorphReveal) ──
    // Opening this panel while another is open morphs that one into this one.
    onOpenedChanged: opened ? PanelSwitcher.open("music") : PanelSwitcher.close("music")
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "music" && root.opened) root.close() }
    }

    // Placement works like ClockDrawer: the bar position comes from the bar settings,
    // and the panel grows out of that screen edge, tucked into the LEFT side.
    readonly property string barPosition: BarSettings.activePosition === "bottom" ? "bottom" : "top"   // left/right fall back to top
    readonly property bool barAtBottom: barPosition === "bottom"
    property int barEdgeOffset: 72         // distance from the screen edge (bar height + margin + gap), same as ClockDrawer
    property int sideMargin: 16            // distance from the left screen edge


    property bool opened: false
    property bool windowVisible: false

    property string title: "Nothing playing"
    property string artist: "Open your music player"
    property string album: ""
    property string player: ""
    property string artUrl: ""
    property string status: "Stopped"
    property real position: 0
    property real duration: 0
    property bool seeking: false
    property double lastSeekAt: 0
    property real trackReveal: 1
    property bool showRemaining: false

    property real volume: 0.7
    property real preMute: 0.7
    readonly property bool muted: volume < 0.005
    property bool shuffle: false
    property string loopMode: "None"
    // when we last changed something, so a slow poll can't undo it on screen
    property double lastVolAt: 0
    property double lastModeAt: 0

    // easter-egg state
    property bool disco: false
    property bool neko: false
    property int artTapCount: 0
    property real discoHue: 0
    property string typed: ""
    property int elevenCount: 0
    property real burst: 1
    property string burstGlyph: "♥"

    // little status pill
    property string toastMsg: ""
    property bool toastOn: false

    readonly property bool playing: status === "Playing"
    readonly property color accent: disco ? Qt.hsla(discoHue, 0.75, 0.6, 1) : Colors.wallAccent

    property real reveal: opened ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: Motion.widget(root.opened ? 440 : 220)
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.opened ? Motion.decel : Motion.accel
        }
    }

    function open() {
        closeTimer.stop()
        windowVisible = true
        opened = true
        poll.running = true
        volPoll.running = true
        Qt.callLater(() => keyScope.forceActiveFocus())   // shortcuts work straight away
    }

    function close() {
        opened = false
        disco = false
        closeTimer.restart()
    }

    function toggle() {
        if (opened) close()
        else open()
    }

    function clock(seconds) {
        const v = Math.max(0, Math.floor(Number(seconds) || 0))
        return Math.floor(v / 60) + ":" + String(v % 60).padStart(2, "0")
    }

    function say(msg) {
        toastMsg = msg
        toastOn = true
        toastTimer.restart()
    }

    function celebrate(glyph) {
        burstGlyph = glyph
        burstAnim.restart()
    }

    function idleLine() {
        const h = new Date().getHours()
        if (h < 5) return "Still up? 🌙 Open a music player"
        if (h < 12) return "Good morning ☀ Open a music player"
        if (h < 18) return "Good afternoon ✦ Open a music player"
        return "Good evening 🌆 Open a music player"
    }

    function titleEgg(t) {
        const eggs = [
            ["never gonna give you up", "You just got rolled 🎤"],
            ["happy birthday", "🎂 make a wish!"],
            ["africa", "🌍 Toto approves"],
            ["baby shark", "🦈 there is no escape now"],
            ["bohemian", "🎸 mamma mia, great pick"],
            ["thunderstruck", "⚡ turn it up"]
        ]
        for (let i = 0; i < eggs.length; i++) {
            if (t.indexOf(eggs[i][0]) >= 0) {
                say(eggs[i][1])
                celebrate("♪")
                return
            }
        }
    }

    function applyState(newTitle, newArtist, newArt, length, newStatus, pos, newAlbum, newPlayer) {
        const t = newTitle.length ? newTitle : "Nothing playing"
        if (t !== title) {
            position = 0
            trackAnim.restart()
            if (newTitle.length) titleEgg(t.toLowerCase())
        }
        title = t
        artist = newTitle.length ? newArtist : idleLine()
        album = newTitle.length ? newAlbum : ""
        player = newTitle.length ? newPlayer : ""
        artUrl = newArt
        duration = length
        status = newStatus
        const fresh = Date.now() - lastSeekAt > 700
        if (!seeking && fresh && (Math.abs(pos - position) > 0.3 || newStatus !== "Playing"))
            position = pos
    }

    function commitSeek() {
        if (duration <= 0) return
        lastSeekAt = Date.now()
        Quickshell.execDetached(["playerctl", "position", String(Math.max(0, Math.min(duration, position)))])
    }

    function skipBy(seconds) {
        if (duration <= 0) return
        position = Math.max(0, Math.min(duration, position + seconds))
        commitSeek()
        say(seconds > 0 ? "⏩ +" + seconds + "s" : "⏪ " + seconds + "s")
    }

    function setVolume(v) {
        volume = Math.max(0, Math.min(1, v))
        lastVolAt = Date.now()
        Quickshell.execDetached(["playerctl", "volume", volume.toFixed(3)])
    }

    function nudgeVolume(delta) {
        if (delta > 0 && volume >= 0.999) {
            elevenCount += 1
            if (elevenCount >= 3) {
                elevenCount = 0
                say("This one goes to 11 🎸")
                return
            }
        } else {
            elevenCount = 0
        }
        setVolume(volume + delta)
        const n = Math.round(volume * 10)
        say("♪ " + "▰".repeat(n) + "▱".repeat(10 - n) + "  " + Math.round(volume * 100) + "%")
    }

    function toggleMute() {
        if (muted) {
            setVolume(preMute > 0.02 ? preMute : 0.5)
            say("🔊 and we're back")
        } else {
            preMute = volume
            setVolume(0)
            say("🔇 shh…")
        }
    }

    function togglePlay() {
        Quickshell.execDetached(["playerctl", "play-pause"])
        status = playing ? "Paused" : "Playing"
        pollSoon.restart()
    }

    function toggleShuffle() {
        lastModeAt = Date.now()
        Quickshell.execDetached(["playerctl", "shuffle", "Toggle"])
        root.shuffle = !root.shuffle
        say(root.shuffle ? "🔀 shuffle on" : "shuffle off")
        pollSoon.restart()
    }

    function cycleLoop() {
        if (root.loopMode === "None") root.loopMode = "Track"
        else if (root.loopMode === "Track") root.loopMode = "Playlist"
        else root.loopMode = "None"
        lastModeAt = Date.now()
        Quickshell.execDetached(["playerctl", "loop", root.loopMode])
        say(root.loopMode === "Track" ? "🔂 repeat one"
            : root.loopMode === "Playlist" ? "🔁 repeat all" : "repeat off")
        pollSoon.restart()
    }

    function changeTrack(direction) {          // "previous" or "next"
        Quickshell.execDetached(["playerctl", direction])
        pollSoon.restart()
    }

    function copyNowPlaying() {
        if (!player.length) return
        Quickshell.execDetached(["wl-copy", artist + " — " + title])
        say("📋 copied")
    }

    function registerArtTap() {
        artTapCount += 1
        artTapReset.restart()
        if (artTapCount >= 5) {
            artTapCount = 0
            disco = !disco
            say(disco ? "🪩 disco mode" : "disco off")
        }
    }

    function typeKey(ch) {
        typed = (typed + ch.toLowerCase()).slice(-8)
        if (typed.endsWith("disco")) {
            typed = ""
            disco = !disco
            say(disco ? "🪩 disco mode" : "disco off")
        } else if (typed.endsWith("neko")) {
            typed = ""
            neko = !neko
            say(neko ? "にゃー 🐈" : "the cat wandered off")
        } else if (typed.endsWith("love")) {
            typed = ""
            celebrate("♥")
            say("♥ love this one")
        }
    }

    NumberAnimation {
        id: trackAnim
        target: root
        property: "trackReveal"
        from: 0
        to: 1
        duration: Motion.widget(480)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
    }

    NumberAnimation {
        id: burstAnim
        target: root
        property: "burst"
        from: 0
        to: 1
        duration: Motion.widget(1600)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
    }

    Timer {
        id: closeTimer
        interval: 260
        onTriggered: root.windowVisible = false
    }

    Timer {
        id: artTapReset
        interval: 900
        onTriggered: root.artTapCount = 0
    }

    Timer {
        id: toastTimer
        interval: 1800
        onTriggered: root.toastOn = false
    }

    FrameAnimation {
        running: root.opened && root.disco
        onTriggered: root.discoHue = (root.discoHue + frameTime * 0.35) % 1
    }

    Process {
        id: poll
        command: ["playerctl", "metadata", "--format",
            ["{{title}}", "{{artist}}", "{{mpris:artUrl}}", "{{mpris:length}}", "{{status}}", "{{position}}",
             "{{album}}", "{{playerName}}"].join("\t")]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.replace(/\n$/, "")
                if (!raw.length) {
                    root.applyState("", "", "", 0, "Stopped", 0, "", "")
                    return
                }
                const f = raw.split("\t")
                root.applyState(
                    f[0] || "", f[1] || "", f[2] || "",
                    (Number(f[3]) || 0) / 1000000,
                    f[4] || "Stopped",
                    (Number(f[5]) || 0) / 1000000,
                    f[6] || "", f[7] || "")
            }
        }
    }

    Process {
        id: volPoll
        command: ["playerctl", "volume"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const v = Number(this.text.trim())
                if (this.text.trim().length && !isNaN(v) && Date.now() - root.lastVolAt > 700) root.volume = Math.max(0, Math.min(1, v))
            }
        }
    }

    // shuffle and repeat are read from the player, so the buttons show its real state
    Process {
        id: shufflePoll
        command: ["playerctl", "shuffle"]
        stdout: StdioCollector {
            onStreamFinished: if (Date.now() - root.lastModeAt > 700) root.shuffle = this.text.trim() === "On"
        }
    }

    Process {
        id: loopPoll
        command: ["playerctl", "loop"]
        stdout: StdioCollector {
            onStreamFinished: if (Date.now() - root.lastModeAt > 700) root.loopMode = this.text.trim() || "None"
        }
    }

    Timer {
        interval: 1000
        running: root.opened
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!poll.running) poll.running = true
            if (!volPoll.running) volPoll.running = true
            if (!shufflePoll.running) shufflePoll.running = true
            if (!loopPoll.running) loopPoll.running = true
        }
    }

    Timer {
        id: pollSoon
        interval: 350
        onTriggered: if (!poll.running) poll.running = true
    }

    FrameAnimation {
        running: root.opened && root.playing && !root.seeking
        onTriggered: {
            if (root.duration > 0)
                root.position = Math.min(root.duration, root.position + frameTime)
        }
    }

    IpcHandler {
        target: "musicwidget"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    component IconButton: Item {
        id: btn
        property string glyph: ""
        property string altGlyph: ""
        property bool showAlt: false
        property int size: 20
        property bool lit: false
        property bool filled: false
        property real corner: height / 2
        readonly property color ink: btn.filled ? Colors.bg : btn.lit ? root.accent : Colors.fg
        signal clicked()

        width: 44
        height: 44
        scale: area.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: Motion.widget(170); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        G2Rect {
            anchors.fill: parent
            radius: area.pressed ? Theme.r(12) : Theme.r(btn.corner)
            color: btn.filled ? root.accent
                : Qt.alpha(Colors.fg, area.containsMouse ? 0.10 : 0)
            opacity: (btn.filled && area.containsMouse) ? 0.88 : 1
            Behavior on radius { NumberAnimation { duration: Motion.widget(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Behavior on color { ColorAnimation { duration: Motion.widget(160) } }
        }
        Text {
            anchors.centerIn: parent
            text: btn.glyph
            color: btn.ink
            font.pixelSize: btn.size
            opacity: btn.showAlt ? 0 : 1
            scale: btn.showAlt ? 0.55 : 1
            Behavior on opacity { NumberAnimation { duration: Motion.widget(180) } }
            Behavior on scale { NumberAnimation { duration: Motion.widget(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        Text {
            anchors.centerIn: parent
            text: btn.altGlyph
            color: btn.ink
            font.pixelSize: btn.size
            opacity: btn.showAlt ? 1 : 0
            scale: btn.showAlt ? 1 : 0.55
            Behavior on opacity { NumberAnimation { duration: Motion.widget(180) } }
            Behavior on scale { NumberAnimation { duration: Motion.widget(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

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
            Behavior on opacity { NumberAnimation { duration: Motion.widget(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }
    }

    component SeekBar: Item {
        id: sk
        property real position: 0
        property real duration: 0
        property real hoverX: 0
        readonly property real progress: duration > 0 ? Math.max(0, Math.min(1, position / duration)) : 0
        readonly property bool active: skMouse.containsMouse || skMouse.pressed
        readonly property real headX: progress * width
        signal seekStart()
        signal seekTo(real position)
        signal seekEnd(bool commit)

        height: 24

        Rectangle {                              // track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: sk.active ? 6 : 4
            radius: height / 2
            color: Qt.alpha(Colors.fg, 0.14)
            Behavior on height { NumberAnimation { duration: Motion.widget(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Rectangle {                          // played part
                width: sk.headX
                height: parent.height
                radius: parent.radius
                color: root.accent
            }
        }
        G2Rect {                                 // handle
            visible: !root.neko
            width: 12
            height: 12
            radius: 6
            opacity: sk.active ? 1 : 0
            x: Math.max(0, Math.min(parent.width - width, sk.headX - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            color: root.accent
            Behavior on opacity { NumberAnimation { duration: Motion.widget(160) } }
        }
        Text {
            visible: root.neko
            text: "🐈"
            font.pixelSize: 16
            x: Math.max(0, Math.min(parent.width - implicitWidth, sk.progress * parent.width - implicitWidth / 2))
            anchors.verticalCenter: parent.verticalCenter
        }

        G2Rect {
            width: bubbleText.implicitWidth + 14
            height: 20
            radius: Theme.r(10)
            color: Qt.alpha(Colors.surface2, 0.95)
            border.width: Preferences.bw(1)
            border.color: Qt.alpha(root.accent, 0.35)
            x: Math.max(0, Math.min(sk.width - width, sk.hoverX - width / 2))
            y: -26
            opacity: (skMouse.containsMouse && sk.duration > 0) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.widget(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
            Text {
                id: bubbleText
                anchors.centerIn: parent
                text: root.clock(skMouse.at(sk.hoverX))
                color: Colors.fg
                font.family: Appearance.font
                font.pixelSize: 10
            }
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
            onPressed: mouse => { sk.hoverX = mouse.x; sk.seekStart(); sk.seekTo(at(mouse.x)) }
            onPositionChanged: mouse => {
                sk.hoverX = mouse.x
                if (pressed) sk.seekTo(at(mouse.x))
            }
            onReleased: sk.seekEnd(true)
            onCanceled: sk.seekEnd(false)
        }
    }

    component EqBars: Item {
        id: eq
        property bool active: false
        property color barColor: Colors.wallAccent
        width: 22
        height: 14
        Row {
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 2
            Repeater {
                model: 5
                G2Rect {
                    required property int index
                    width: 3
                    radius: Theme.r(1.5)
                    color: eq.barColor
                    opacity: eq.active ? 0.95 : 0.35
                    property real phase: index * 0.7
                    height: eq.active
                        ? 4 + 10 * (0.5 + 0.5 * Math.sin(eqClock.t * (3.2 + index * 0.55) + phase))
                        : 3
                    anchors.bottom: parent.bottom
                }
            }
        }
        FrameAnimation {
            id: eqClock
            property real t: 0
            running: eq.active && root.opened
            onTriggered: t += frameTime
        }
    }

    PanelWindow {
        id: panel
        screen: ShellState.focusedScreen

        // Fullscreen + input mask: the card can morph to/from anywhere on screen,
        // while clicks outside it still reach the windows below.
        anchors { top: true; bottom: true; left: true; right: true }
        mask: Region { item: root.opened ? cardSlot : null }
        visible: root.opened || morph.t > 0
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:musicwidget"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Where the card sits just below (or above) the bar: centred under the compact bar,
        // top-left (or bottom-left) with the spacious bar.
        Item {
            id: cardSlot
            readonly property bool centered: BarSettings.style === "island"
            x: BarSettings.slide ? 0 : centered ? Math.round((parent.width - width) / 2) : root.sideMargin
            y: root.barAtBottom ? parent.height - root.barEdgeOffset - height : root.barEdgeOffset
            width: 420
            height: 282
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "music"
            slideFrom: "left"
            fromBar: BarSettings.style === "island"   // compact bar: spawn from the pill
            shown: root.opened
            originItem: cardSlot
            screenName: panel.screen ? panel.screen.name : ""
            // Plain open: grows out of the bar from the corner nearest it.
            openPivot: Qt.point(cardSlot.centered ? 0.5 : 0, root.barAtBottom ? 1 : 0)
            openScaleX: 0.72
            openScaleY: 0.5
            openX: cardSlot.centered ? 0 : -22
            openY: root.barAtBottom ? 14 : -14

        SlideSurface { target: keyScope; edge: "left" }

        Item {
            id: keyScope
            x: cardSlot.x
            y: cardSlot.y
            width: cardSlot.width
            height: cardSlot.height
            focus: root.opened
            Keys.onPressed: event => {
                switch (event.key) {
                case Qt.Key_Escape:
                    root.close()
                    event.accepted = true
                    return
                case Qt.Key_Space:
                    root.togglePlay()
                    event.accepted = true
                    return
                case Qt.Key_Left:
                    root.changeTrack("previous")
                    event.accepted = true
                    return
                case Qt.Key_Right:
                    root.changeTrack("next")
                    event.accepted = true
                    return
                case Qt.Key_Up:
                    root.nudgeVolume(0.05)
                    event.accepted = true
                    return
                case Qt.Key_Down:
                    root.nudgeVolume(-0.05)
                    event.accepted = true
                    return
                case Qt.Key_M:
                    root.toggleMute()
                    event.accepted = true
                    return
                case Qt.Key_Comma:
                    root.skipBy(-10)
                    event.accepted = true
                    return
                case Qt.Key_Period:
                    root.skipBy(10)
                    event.accepted = true
                    return
                }
                if (event.text.length === 1) root.typeKey(event.text)
            }

            G2Rect {
                id: card
                anchors.fill: parent
                radius: Theme.r(28)
                color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
                clip: true
                border.width: BarSettings.slide && !root.disco ? 0 : Preferences.bw(root.disco ? 2 : 1)
                border.color: root.disco ? Qt.alpha(root.accent, 0.9) : Surface.border

                RoundedImage {
                    id: art
                    x: 24
                    y: 24
                    width: 120
                    height: 120
                    radius: root.disco ? 60 : Theme.r(18)
                    source: root.artUrl
                    scale: (0.94 + 0.06 * root.trackReveal)
                        * (root.disco ? 1 + 0.05 * Math.max(0, Math.sin(discoPulse.t * 7)) : 1)
                    Behavior on radius { NumberAnimation { duration: Motion.widget(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

                    Text {
                        anchors.centerIn: parent
                        text: root.disco ? "🕺" : "♪"
                        color: root.accent
                        font.pixelSize: root.disco ? 34 : 38
                        opacity: art.status === Image.Ready ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: Motion.widget(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }

                    G2Rect {
                        anchors.fill: parent
                        radius: art.radius
                        color: Qt.alpha("black", 0.5)
                        opacity: root.muted ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.widget(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        Text {
                            anchors.centerIn: parent
                            text: "🔇"
                            font.pixelSize: 26
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) root.toggleMute()
                            else root.registerArtTap()
                        }
                        onWheel: function(w) {
                            root.nudgeVolume(w.angleDelta.y > 0 ? 0.04 : -0.04)
                        }
                    }
                }

                G2Rect {
                    x: 164
                    y: 136
                    height: 22
                    width: Math.min(236, toastLabel.implicitWidth + 22)
                    radius: Theme.r(12)
                    color: Qt.alpha(Colors.surface2, 0.8)
                    border.width: Preferences.bw(1)
                    border.color: Qt.alpha(root.accent, 0.35)
                    opacity: root.toastOn ? 1 : 0
                    scale: root.toastOn ? 1 : 0.9
                    transformOrigin: Item.Left
                    Behavior on opacity { NumberAnimation { duration: Motion.widget(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on scale { NumberAnimation { duration: Motion.widget(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Text {
                        id: toastLabel
                        anchors.centerIn: parent
                        width: parent.width - 16
                        horizontalAlignment: Text.AlignHCenter
                        text: root.toastMsg
                        color: Colors.fg
                        font.family: Appearance.font
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                Column {
                    x: 164
                    y: 24 + Math.round((120 - height) / 2)
                    width: parent.width - 164 - 40
                    spacing: 6
                    opacity: root.trackReveal
                    transform: Translate { x: (1 - root.trackReveal) * 14 }

                    Row {
                        spacing: 6
                        height: 16
                        EqBars {
                            active: root.playing
                            barColor: root.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.status
                                + (root.player.length ? " on " + root.player.split(".")[0] : "")
                                + (new Date().getHours() < 5 && root.playing ? "  🌙" : "")
                            color: Colors.label2
                            font.family: Appearance.font
                            font.pixelSize: 10
                        }
                        Text {
                            visible: root.disco
                            text: "·  DISCO"
                            color: Qt.hsla((root.discoHue + 0.5) % 1, 0.85, 0.65, 1)
                            font.family: Appearance.font
                            font.pixelSize: 9
                            font.letterSpacing: 1.2
                            font.weight: Font.DemiBold
                        }
                    }

                    Item {
                        id: titleBox
                        width: parent.width
                        height: titleText.implicitHeight
                        clip: true
                        property real scrollT: 0
                        readonly property real overflow: Math.max(0, titleText.implicitWidth - width)
                        onOverflowChanged: if (overflow <= 0) scrollT = 0

                        Text {
                            id: titleText
                            x: -titleBox.scrollT * titleBox.overflow
                            text: root.title
                            color: root.disco ? Qt.hsla(root.discoHue, 0.7, 0.75, 1) : Colors.fg
                            font.family: Appearance.font
                            font.pixelSize: 20
                            font.weight: Font.Bold
                        }
                        SequentialAnimation {
                            running: titleBox.overflow > 0 && root.opened
                            loops: Animation.Infinite
                            PauseAnimation { duration: Motion.widget(1600) }
                            NumberAnimation {
                                target: titleBox
                                property: "scrollT"
                                from: 0
                                to: 1
                                duration: Motion.widget(Math.max(1500, titleBox.overflow * 28))
                                easing.type: Easing.InOutSine
                            }
                            PauseAnimation { duration: Motion.widget(1400) }
                            NumberAnimation {
                                target: titleBox
                                property: "scrollT"
                                to: 0
                                duration: Motion.widget(500)
                                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onDoubleClicked: root.copyNowPlaying()
                        }
                    }
                    Text {
                        width: parent.width
                        text: root.artist
                        color: Colors.label2
                        font.family: Appearance.font
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: root.album.length > 0
                        width: parent.width
                        text: root.album
                        color: Qt.alpha(Colors.label2, 0.65)
                        font.family: Appearance.font
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                Text {
                    x: parent.width - 38
                    y: 18
                    text: "×"
                    color: closeArea.containsMouse ? Colors.fg : Colors.label2
                    font.pixelSize: 22
                    rotation: closeArea.containsMouse ? 90 : 0
                    scale: closeArea.pressed ? 0.8 : 1
                    Behavior on rotation { NumberAnimation { duration: Motion.widget(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on scale { NumberAnimation { duration: Motion.widget(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on color { ColorAnimation { duration: Motion.widget(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }

                SeekBar {
                    x: 24
                    y: 160
                    width: parent.width - 48
                    position: root.position
                    duration: root.duration
                    onSeekStart: root.seeking = true
                    onSeekTo: p => root.position = p
                    onSeekEnd: commit => {
                        root.seeking = false
                        if (commit) root.commitSeek()
                    }
                }

                Item {
                    x: 24
                    y: 186
                    width: parent.width - 48
                    height: 14
                    Text {
                        anchors.left: parent.left
                        text: root.clock(root.position)
                        color: Colors.label2
                        font.family: Appearance.font
                        font.pixelSize: 10
                    }
                    Text {
                        id: totalLabel
                        anchors.right: parent.right
                        text: root.showRemaining
                            ? "-" + root.clock(root.duration - root.position)
                            : root.clock(root.duration)
                        color: totalArea.containsMouse ? Colors.fg : Colors.label2
                        font.family: Appearance.font
                        font.pixelSize: 10
                        Behavior on color { ColorAnimation { duration: Motion.widget(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        MouseArea {
                            id: totalArea
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.showRemaining = !root.showRemaining
                        }
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 212
                    height: 52
                    spacing: 14

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "󰒝"
                        size: 18
                        lit: root.shuffle
                        onClicked: root.toggleShuffle()
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 60
                        height: 48
                        glyph: "󰒮"
                        size: 22
                        onClicked: root.changeTrack("previous")
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 52
                        height: 52
                        glyph: "󰐊"
                        altGlyph: "󰏤"
                        showAlt: root.playing
                        filled: true
                        corner: height / 2
                        size: 26
                        onClicked: root.togglePlay()
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 60
                        height: 48
                        glyph: "󰒭"
                        size: 22
                        onClicked: root.changeTrack("next")
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: root.loopMode === "Track" ? "󰑘" : "󰑖"
                        size: 18
                        lit: root.loopMode !== "None"
                        onClicked: root.cycleLoop()
                    }
                }

                Repeater {
                    model: root.burst < 1 ? 9 : 0
                    Text {
                        required property int index
                        text: root.burstGlyph
                        color: Qt.hsla((0.92 + index * 0.04) % 1, 0.75, 0.7, 1)
                        font.pixelSize: 14 + (index % 3) * 4
                        x: 30 + (index * 43) % Math.max(40, card.width - 60)
                        y: card.height - 40 - root.burst * (90 + (index % 4) * 30)
                        rotation: Math.sin(index + root.burst * 6) * 18
                        opacity: Math.sin(Math.PI * root.burst)
                    }
                }

                Repeater {
                    model: root.disco ? 12 : 0
                    G2Rect {
                        required property int index
                        width: 4 + (index % 3)
                        height: width
                        radius: width / 2
                        color: Qt.hsla((root.discoHue + index * 0.08) % 1, 0.85, 0.6, 0.85)
                        x: 20 + (index * 31) % Math.max(40, card.width - 40)
                        y: 20 + ((index * 47) % Math.max(40, card.height - 40))
                        opacity: 0.35 + 0.4 * Math.sin(discoPulse.t * 2 + index)
                    }
                }
                FrameAnimation {
                    id: discoPulse
                    property real t: 0
                    running: root.disco && root.opened
                    onTriggered: t += frameTime
                }
            }
        }
        }
    }
}
