// NotificationCenter.qml - notification daemon + popups + history panel (replaces swaync).
// Same pattern as ClipboardPanel / Dock: Scope root, MorphReveal, PanelSwitcher hand-off,
// fullscreen window with an input mask, Colors / Appearance / Theme tokens.
//
// Needs:   quickshell (Quickshell.Services.Notifications). Stop swaync / mako / dunst first:
//          only one program can own org.freedesktop.Notifications.
// IPC:     qs ipc call notifications toggle | open | close | toggleDnd | clear | count | isDnd | status | test
// Popups:  bottom-right, fluid slide-in from the right edge (no bounce), stack glides as cards come and go.
//          3 s (critical stays until dismissed), hover pauses the timer.
// Panel:   top-right, grouped by app, relative timestamps, Do Not Disturb, Clear All.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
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

Scope {
    id: root

    // ── Hand-off with the other panels (PanelSwitcher + MorphReveal) ──
    onOpenedChanged: {
        if (opened) { clearPopups(); PanelSwitcher.open("notifications") }
        else PanelSwitcher.close("notifications")
    }
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "notifications" && root.opened) root.opened = false }
    }

    // ── settings (mirrors your swaync config.json) ──
    property int popupWidth: 360
    property int popupMargin: 12          // distance from the right edge
    property int popupBottomInset: 16     // distance from the bottom edge
    property int centerWidth: 380
    property int centerMargin: 10
    property int timeoutNormal: 3         // seconds
    property int timeoutLow: 3
    property int timeoutCritical: 0       // 0 = stays until dismissed
    property bool grouping: true
    property var soundCommand: ["paplay", (Quickshell.env("RICE_SOUNDS") || "/usr/share/sounds") + "/freedesktop/stereo/message-new-instant.oga"]

    // ── state ──
    property bool opened: false
    // Do Not Disturb for notifications: kept in step with Preferences.notifyDnd so the
    // bell button here and the saved preference are the same setting, and it survives
    // restarts.
    property bool dnd: false
    Component.onCompleted: dnd = Preferences.notifyDnd
    Connections {
        target: Preferences
        function onNotifyDndChanged() { root.dnd = Preferences.notifyDnd; if (root.dnd) root.clearPopups() }
    }
    property var collapsed: ({})          // group key -> true
    property var stamps: ({})             // notification id -> arrival time (ms)
    property real now: Date.now()
    readonly property var items: server.trackedNotifications.values
    readonly property int count: items.length
    readonly property var groups: buildGroups(items)

    function open() { opened = true }
    function toggle() { opened = !opened }
    function setDnd(v) {
        dnd = !!v
        if (dnd) clearPopups()
        if (Preferences.notifyDnd !== dnd) Preferences.set("notifyDnd", dnd)
    }

    function findNotif(id) {
        const v = server.trackedNotifications.values
        for (let i = 0; i < v.length; i++) if (v[i].id === id) return v[i]
        return null
    }

    function timeoutFor(n) {
        if (!n) return 0
        if (n.urgency === NotificationUrgency.Critical)
            return (n.expireTimeout > 0 ? n.expireTimeout : timeoutCritical) * 1000
        if (n.expireTimeout > 0) return n.expireTimeout * 1000
        return (n.urgency === NotificationUrgency.Low ? timeoutLow : timeoutNormal) * 1000
    }

    function buildGroups(list) {
        const arr = []
        for (let i = 0; i < list.length; i++) arr.push(list[i])
        arr.sort((a, b) => (root.stamps[b.id] || 0) - (root.stamps[a.id] || 0))
        const out = [], idx = {}
        for (let i = 0; i < arr.length; i++) {
            const n = arr[i]
            const key = root.grouping ? (n.appName || "Unknown") : "*"
            if (idx[key] === undefined) { idx[key] = out.length; out.push({ key: key, app: key, items: [] }) }
            out[idx[key]].items.push(n)
        }
        return out
    }

    function toggleGroup(key) {
        const c = Object.assign({}, collapsed)
        c[key] = !c[key]
        collapsed = c
    }

    function clearAll() {
        const v = server.trackedNotifications.values
        const list = []
        for (let i = 0; i < v.length; i++) list.push(v[i])
        clearPopups()
        for (let i = 0; i < list.length; i++) list[i].dismiss()
    }
    function clearGroup(g) {
        const list = g.items.slice()
        for (let i = 0; i < list.length; i++) list[i].dismiss()
    }

    // popups: ONE bubble per app. New messages from the same app merge into its bubble. ----
    property var popupIds: ({})           // app key -> notification ids in that bubble, newest first
    property var popupObjs: ({})          // app key -> the notification objects themselves (fallback when the tracked list lags)
    function popupKey(n) { return n.appName || "Unknown" }

    function showPopup(n) {
        const key = popupKey(n)
        const ids = (popupIds[key] || []).filter(i => i !== n.id)
        ids.unshift(n.id)
        popupIds[key] = ids.slice(0, 20)
        const objs = (popupObjs[key] || []).filter(o => o && o.id !== n.id)
        objs.unshift(n)
        popupObjs[key] = objs.slice(0, 20)
        for (let i = 0; i < popupModel.count; i++) {
            if (popupModel.get(i).key === key) {          // bubble exists: merge into it
                popupModel.setProperty(i, "leaving", false)
                popupModel.setProperty(i, "rev", popupModel.get(i).rev + 1)
                return
            }
        }
        popupModel.insert(0, { key: key, leaving: false, rev: 0 })
    }
    // live notification objects of a bubble, newest first (rev only exists to re-run bindings)
    function bubbleNotifs(key, rev) {
        const ids = popupIds[key] || []
        const out = []
        const objs = popupObjs[key] || []
        for (let i = 0; i < ids.length; i++) {
            let n = findNotif(ids[i])
            if (!n) n = objs.find(o => o && o.id === ids[i]) || null
            if (n) out.push(n)
        }
        return out
    }
    // a notification was closed by its app or dismissed: take it out of its bubble
    function dropPopupId(id) {
        for (let i = 0; i < popupModel.count; i++) {
            const key = popupModel.get(i).key
            const ids = popupIds[key] || []
            if (ids.indexOf(id) < 0) continue
            popupIds[key] = ids.filter(x => x !== id)
            if (popupIds[key].length === 0) hidePopup(key)
            else popupModel.setProperty(i, "rev", popupModel.get(i).rev + 1)
            return
        }
    }
    function hidePopup(key) {
        for (let i = 0; i < popupModel.count; i++)
            if (popupModel.get(i).key === key) { popupModel.setProperty(i, "leaving", true); return }
    }
    function removePopup(key) {
        const ids = popupIds[key] || []
        const transient = []
        for (let i = 0; i < ids.length; i++) {
            const n = findNotif(ids[i])
            if (n && n.transient) transient.push(n)       // transient notifications are popup-only
        }
        delete popupIds[key]
        delete popupObjs[key]
        for (let i = 0; i < popupModel.count; i++)
            if (popupModel.get(i).key === key) { popupModel.remove(i); break }
        for (let i = 0; i < transient.length; i++) transient[i].dismiss()
    }
    function clearPopups() { popupModel.clear(); popupIds = ({}); popupObjs = ({}) }
    ListModel { id: popupModel }

    // helpers for the cards ----------------------------------------------------------------
    function rel(id, nowMs) {
        const t = stamps[id]
        if (!t) return ""
        const s = Math.max(0, Math.floor((nowMs - t) / 1000))
        if (s < 60) return "now"
        const m = Math.floor(s / 60)
        if (m < 60) return m + "m ago"
        const h = Math.floor(m / 60)
        if (h < 24) return h + "h ago"
        return Math.floor(h / 24) + "d ago"
    }
    function iconSource(n) {
        if (!n) return ""
        if (n.image && n.image !== "") return n.image
        const a = n.appIcon || ""
        if (a === "") return ""
        if (a.startsWith("/")) return "file://" + a
        if (a.startsWith("file://") || a.startsWith("image://")) return a
        return Quickshell.iconPath(a, true)
    }
    function actionList(n) {
        const out = []
        if (!n) return out
        const a = n.actions
        for (let i = 0; i < a.length; i++)
            if (a[i].identifier !== "default" && a[i].text !== "") out.push(a[i])
        return out
    }
    function hasDefault(n) {
        if (!n) return false
        const a = n.actions
        for (let i = 0; i < a.length; i++) if (a[i].identifier === "default") return true
        return false
    }
    function invokeDefault(n) {
        const a = n.actions
        for (let i = 0; i < a.length; i++) if (a[i].identifier === "default") { a[i].invoke(); return }
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.now = Date.now()
    }

    // ── the daemon ──
    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: true
        actionsSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: n => {
            root.stamps[n.id] = Date.now()      // before tracking, so grouping can sort by it
            root.now = Date.now()
            n.tracked = true                    // keeps it in the history
            const critical = n.urgency === NotificationUrgency.Critical
            if (root.dnd && !critical) return
            if (!root.opened) root.showPopup(n)
            if (n.urgency === NotificationUrgency.Normal && root.soundCommand.length > 0)
                Quickshell.execDetached(root.soundCommand)
        }
    }

    IpcHandler {
        target: "notifications"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.opened = false }
        function toggleDnd(): void { root.setDnd(!root.dnd) }
        function clear(): void { root.clearAll() }
        function count(): int { return root.count }
        function isDnd(): bool { return root.dnd }
        // qs ipc call notifications test  ->  same as: notify-send "Hello" "It works"
        function test(): void { Quickshell.execDetached(["notify-send", "Hello", "It works"]) }
        // One JSON line for scripts that poll the notification state.
        function status(): string {
            const c = root.count
            const alt = (root.dnd ? "dnd-" : "") + (c > 0 ? "notification" : "none")
            return JSON.stringify({
                text: String(c),
                alt: alt,
                class: alt,
                tooltip: c === 0 ? "No notifications" : c + (c === 1 ? " notification" : " notifications")
            })
        }
    }

    // ── one notification card (used by the popups and by the panel) ──
    component NotifCard: G2Rect {
        id: card

        property var svc: null                // the NotificationCenter (inline components cannot see `root`)
        property var notif: null
        property bool popup: false
        property bool shown: true
        readonly property int nid: notif ? notif.id : 0
        readonly property bool critical: notif ? notif.urgency === NotificationUrgency.Critical : false
        readonly property bool hovered: hh.hovered
        readonly property bool hasDefault: card.svc.hasDefault(notif)
        readonly property var extraActions: card.svc.actionList(notif)
        property var earlier: []              // older messages merged into this bubble
        property int stackCount: 1


        signal closeRequested()
        signal finishedHiding()
        signal notifClosed(int id)

        height: lay.implicitHeight + 28
        radius: Theme.r(popup ? 26 : 22)
        color: {
            var base = popup ? Colors.bg : (hh.hovered ? Colors.surface2 : Colors.fill3)
            return Theme.alpha(base, BarSettings.panelAlpha)
        }
        border.width: critical ? 1.5 : Preferences.bw(popup ? 1 : 0)
        border.color: critical ? Theme.cDanger : Theme.alpha(Colors.hairline, 0.3)
        layer.enabled: BarSettings.shadows && popup
        layer.effect: MultiEffect {
            shadowEnabled: BarSettings.shadows && card.popup
            shadowColor: "#000000"
            shadowOpacity: Surface.shadowOpacity
            shadowBlur: BarSettings.shadowSize
            shadowVerticalOffset: BarSettings.shadowLength * 0.7
            autoPaddingEnabled: true
        }
        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }

        // ── motion state (popups only; panel cards sit at their final values) ──
        property real t: popup ? 0 : 1        // arrival: 0 = off to the right, 1 = settled (never overshoots)
        property real ct: popup ? 0 : 1       // content glides in a beat after the card
        property real out: 0                  // departure: 0 = in place, 1 = gone off to the right
        property real gone: 0                 // the slot closing up so the stack below glides down
        property real bump: 0                 // gentle swell when a message merges in
        property real press: tap.pressed ? 1 : 0   // finger-down squeeze, like iOS banners
        // iOS-like spring: lands with a tiny (~3%) overshoot and settles softly
        readonly property var spring: Motion.decel
        Behavior on press { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: card.spring } }

        function pulse() { bumpAnim.restart() }

        // One continuous motion: the card slides in from the right edge while easing up to full size,
        // fast at first and then a long soft landing. Nothing bounces.
        readonly property bool slides: popup && BarSettings.slide
        opacity: slides ? Math.min(1, t * 1.25) * (1 - out) : popup ? Math.min(1, t * 3) * (1 - out) : 1
        transform: [
            Scale {
                origin.x: card.width
                origin.y: card.height
                xScale: card.slides ? 1 : 0.90 + 0.10 * card.t + 0.03 * card.bump - 0.04 * card.out - 0.03 * card.press
                yScale: card.slides ? 1 : 0.90 + 0.10 * card.t + 0.03 * card.bump - 0.04 * card.out - 0.03 * card.press
            },
            Translate { x: card.slides ? (card.width + 60) * (1 - card.t + card.out) : card.popup ? 90 * (1 - card.t) + 70 * card.out : 0 }
        ]

        onShownChanged: {
            if (!popup) return
            if (shown) { outAnim.stop(); out = 0; gone = 0; inAnim.restart() }
            else { inAnim.stop(); outAnim.restart() }
        }
        Component.onCompleted: if (popup) inAnim.start()

        SequentialAnimation {
            id: bumpAnim
            NumberAnimation { target: card; property: "bump"; to: 1; duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            NumberAnimation { target: card; property: "bump"; to: 0; duration: Motion.panel(520); easing.type: Easing.BezierSpline; easing.bezierCurve: card.spring }
        }

        ParallelAnimation {
            id: inAnim
            NumberAnimation { target: card; property: "t"; to: 1; duration: Motion.panel(560); easing.type: Easing.BezierSpline; easing.bezierCurve: card.spring }
            SequentialAnimation {
                PauseAnimation { duration: Motion.panel(70) }
                NumberAnimation { target: card; property: "ct"; to: 1; duration: Motion.panel(340); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }
            }
        }
        // leave: slide out and fade, and while it goes the slot closes up so the others glide into place
        SequentialAnimation {
            id: outAnim
            ParallelAnimation {
                NumberAnimation { target: card; property: "out"; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
                NumberAnimation { target: card; property: "ct"; to: 0; duration: Motion.panel(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accel }
                SequentialAnimation {
                    PauseAnimation { duration: Motion.panel(70) }
                    NumberAnimation { target: card; property: "gone"; to: 1; duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut }
                }
            }
            ScriptAction { script: card.finishedHiding() }
        }

        HoverHandler {
            id: hh
            cursorShape: card.hasDefault ? Qt.PointingHandCursor : Qt.ArrowCursor
        }
        TapHandler {
            id: tap
            onTapped: {
                if (!card.notif) return
                if (card.hasDefault) { card.svc.invokeDefault(card.notif); card.notif.dismiss() }
                else if (card.popup) card.closeRequested()
            }
        }

        Connections {
            target: card.notif
            ignoreUnknownSignals: true
            function onClosed() { card.notifClosed(card.nid) }
        }

        Row {
            id: lay
            x: 14; y: 14
            width: card.width - 28
            spacing: 12
            opacity: card.popup ? card.ct : 1
            transform: Translate { x: card.popup ? 26 * (1 - card.ct) : 0 }

            // icon / image
            Item {
                id: ic
                width: 44; height: 44
                readonly property string src: card.svc.iconSource(card.notif)

                G2Rect { anchors.fill: parent; radius: Theme.r(14); color: Colors.surface2 }
                StyledText {
                    anchors.centerIn: parent
                    visible: img.status !== Image.Ready
                    text: card.critical ? "󰀦" : "󰂚"
                    color: card.critical ? Theme.cDanger : Colors.wallAccent
                    font.pixelSize: 20
                }
                Image {
                    id: img
                    anchors.fill: parent
                    source: ic.src
                    sourceSize: Qt.size(96, 96)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }
                G2Rect {
                    id: icMask
                    anchors.fill: parent
                    radius: Theme.r(14)
                    visible: false
                    layer.enabled: true
                }
                MultiEffect {
                    anchors.fill: parent
                    source: img
                    maskEnabled: true
                    maskSource: icMask
                    visible: img.status === Image.Ready
                }
            }

            Column {
                id: tc
                width: lay.width - 44 - 12
                spacing: 3

                Item {
                    width: parent.width
                    height: 14

                    StyledText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 96
                        text: (card.notif ? card.notif.appName : "").toUpperCase()
                        color: Colors.label2
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                        elide: Text.ElideRight
                    }
                    StyledText {
                        id: timeT
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.svc.rel(card.nid, card.svc.now)
                        color: Colors.label2
                        font.pixelSize: 11
                        opacity: hh.hovered ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    // how many messages are merged in this bubble
                    G2Rect {
                        anchors.right: timeT.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        visible: card.popup && card.stackCount > 1
                        height: 16
                        width: Math.max(16, countText.implicitWidth + 10)
                        radius: Theme.r(8)
                        color: Colors.wallAccent
                        StyledText {
                            id: countText
                            anchors.centerIn: parent
                            text: card.stackCount
                            font.pixelSize: 11
                            font.bold: true
                            color: Colors.bg
                        }
                    }
                    // close button (replaces the time while hovering)
                    G2Rect {
                        anchors.right: parent.right
                        anchors.rightMargin: -4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22; radius: Theme.r(11)
                        color: xArea.containsMouse ? Colors.wallAccent : Colors.surface2
                        opacity: hh.hovered ? 1 : 0
                        visible: opacity > 0
                        scale: xArea.pressed ? 0.85 : 1
                        Behavior on opacity { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        StyledText {
                            anchors.centerIn: parent
                            text: "󰅖"
                            font.pixelSize: 11
                            color: xArea.containsMouse ? Colors.bg : Colors.fg
                        }
                        MouseArea {
                            id: xArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (card.popup) card.closeRequested()
                                else if (card.notif) card.notif.dismiss()
                            }
                        }
                    }
                }

                StyledText {
                    width: parent.width
                    text: card.notif ? card.notif.summary : ""
                    font.pixelSize: 14
                    font.bold: true
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                StyledText {
                    width: parent.width
                    visible: text !== ""
                    text: card.notif ? card.notif.body : ""
                    textFormat: Text.StyledText
                    font.pixelSize: 12
                    opacity: 0.8
                    wrapMode: Text.Wrap
                    maximumLineCount: card.popup ? 3 : 4
                    elide: Text.ElideRight
                }

                Column {
                    width: parent.width
                    spacing: 2
                    topPadding: 2
                    visible: card.popup && card.earlier.length > 0
                    Repeater {
                        model: card.earlier
                        delegate: StyledText {
                            required property var modelData
                            width: tc.width
                            text: modelData ? (modelData.summary + (modelData.body ? ": " + modelData.body : "")) : ""
                            textFormat: Text.StyledText
                            font.pixelSize: 11
                            opacity: 0.5
                            maximumLineCount: 1
                            elide: Text.ElideRight
                        }
                    }
                    StyledText {
                        visible: card.stackCount - 1 > card.earlier.length
                        text: "+" + (card.stackCount - 1 - card.earlier.length) + " earlier"
                        font.pixelSize: 11
                        color: Colors.label2
                    }
                }

                Flow {
                    width: parent.width
                    spacing: 6
                    visible: card.extraActions.length > 0
                    topPadding: 4
                    Repeater {
                        model: card.extraActions
                        delegate: G2Rect {
                            id: btn
                            required property var modelData
                            height: 28
                            width: btnText.implicitWidth + 24
                            radius: Theme.r(14)
                            color: btnArea.containsMouse ? Colors.wallAccent : Colors.surface2
                            scale: btnArea.pressed ? 0.94 : 1
                            Behavior on color { ColorAnimation { duration: Motion.panel(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            StyledText {
                                id: btnText
                                anchors.centerIn: parent
                                text: btn.modelData.text
                                font.pixelSize: 12
                                font.bold: true
                                color: btnArea.containsMouse ? Colors.bg : Colors.fg
                            }
                            MouseArea {
                                id: btnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    btn.modelData.invoke()
                                    if (card.notif) card.notif.dismiss()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ═════════════════════════ popups (bottom-right) ═════════════════════════
    PanelWindow {
        id: popupWin
        screen: ShellState.focusedScreen
        anchors { top: true; bottom: true; right: true }
        implicitWidth: root.popupWidth + root.popupMargin * 2
        visible: true                     // always mapped: creating the window per notification was the delay
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: popupModel.count > 0 ? popupList : null }   // nothing to click on when empty
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:notification-popups"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        ListView {
            id: popupList
            anchors {
                right: parent.right
                rightMargin: root.popupMargin
                bottom: parent.bottom
                bottomMargin: root.popupBottomInset
            }
            width: root.popupWidth
            height: Math.min(contentHeight, parent.height - root.popupBottomInset * 2)
            verticalLayoutDirection: ListView.BottomToTop
            interactive: false
            spacing: 0
            model: popupModel

            displaced: Transition {
                NumberAnimation { properties: "y"; duration: Motion.panel(520); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1.3, 0.36, 1.0, 1, 1] }
            }

            delegate: Item {
                id: slot
                required property string key
                required property bool leaving
                required property int rev
                readonly property var stack: root.bubbleNotifs(key, rev)
                width: popupList.width
                // grows open as the card arrives and closes up as it leaves, so the stack moves like liquid
                height: (pc.height + 10) * Math.min(1, pc.t) * (1 - pc.gone)

                // a new message merged into this bubble: bounce it and restart the timer
                onRevChanged: { pc.pulse(); tm.restart() }

                NotifCard {
                    id: pc
                    svc: root
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    popup: true
                    shown: !slot.leaving
                    notif: slot.stack.length > 0 ? slot.stack[0] : null
                    earlier: slot.stack.slice(1, 3)
                    stackCount: slot.stack.length
                    onCloseRequested: root.hidePopup(slot.key)
                    onNotifClosed: id => root.dropPopupId(id)
                    onFinishedHiding: root.removePopup(slot.key)
                    Component.onCompleted: Qt.callLater(() => { if (!pc.notif) root.removePopup(slot.key) })
                }

                // Auto-hide. Hovering pauses it; critical (timeout 0) stays until dismissed.
                Timer {
                    id: tm
                    interval: Math.max(1, root.timeoutFor(pc.notif))
                    running: !slot.leaving && root.timeoutFor(pc.notif) > 0 && !pc.hovered
                    onTriggered: root.hidePopup(slot.key)
                }
            }
        }
    }

    // ═════════════════════════ history panel (top-right) ═════════════════════════
    PanelWindow {
        id: panel
        screen: ShellState.focusedScreen
        visible: root.opened || morph.t > 0
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.opened ? bodySlot : null }
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:notifications"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Connections {
            target: root
            function onOpenedChanged() { if (root.opened) focusTimer.restart() }
        }
        Timer { id: focusTimer; interval: 60; onTriggered: keys.forceActiveFocus() }

        // Where the panel sits: top-right, full height minus margins.
        Item {
            id: bodySlot
            anchors {
                top: parent.top
                right: parent.right
                topMargin: BarSettings.slide ? 22 : root.centerMargin
                rightMargin: BarSettings.slide ? 0 : root.centerMargin
            }
            width: root.centerWidth
            height: parent.height - (BarSettings.slide ? 22 : root.centerMargin) * 2
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "notifications"
            slideFrom: "right"
            fromBar: BarSettings.style === "island"   // compact bar: spawn from the pill
            shown: root.opened
            originItem: bodySlot
            screenName: panel.screen ? panel.screen.name : ""
            openScaleX: 0.95
            openScaleY: 0.95
            openX: BarSettings.slide ? 26 : 0
            openY: BarSettings.slide ? 0 : 12
            openPivot: Qt.point(1, 0)

            SlideSurface { target: body; edge: "right" }

            G2Rect {
                id: body
                x: bodySlot.x
                y: bodySlot.y
                width: bodySlot.width
                height: bodySlot.height
                radius: Theme.r(28)
                color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
                clip: true

                Item {
                    id: keys
                    anchors.fill: parent
                    focus: root.opened
                    Keys.onEscapePressed: root.opened = false
                    Keys.onDeletePressed: root.clearAll()
                }

                // ── header ──
                StyledText {
                    x: 26; y: 22
                    text: "Notifications"
                    font.pixelSize: 18
                    font.bold: true
                }
                StyledText {
                    x: 26; y: 48
                    text: root.count === 0 ? "All caught up"
                        : root.count + (root.count === 1 ? " notification" : " notifications")
                    color: Colors.label2
                    font.pixelSize: 11
                }

                G2Rect {
                    id: clearBtn
                    anchors { right: parent.right; rightMargin: 26; top: parent.top; topMargin: 26 }
                    height: 32
                    width: clearText.implicitWidth + 28
                    radius: Theme.r(16)
                    visible: root.count > 0
                    color: clearArea.containsMouse ? Colors.wallAccent : Colors.surface2
                    scale: clearArea.pressed ? 0.92 : (clearArea.containsMouse ? 1.06 : 1)
                    Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    Behavior on scale { NumberAnimation { duration: Motion.panel(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    StyledText {
                        id: clearText
                        anchors.centerIn: parent
                        text: "Clear All"
                        font.pixelSize: 12
                        font.bold: true
                        color: clearArea.containsMouse ? Colors.bg : Colors.fg
                    }
                    MouseArea {
                        id: clearArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.clearAll()
                    }
                }

                // ── Do Not Disturb ──
                G2Rect {
                    id: dndRow
                    x: 20; y: 80
                    width: parent.width - 40
                    height: 56
                    radius: Theme.r(22)
                    color: Colors.fill3

                    StyledText {
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.dnd ? "󰂛" : "󰂚"
                        font.pixelSize: 18
                        color: root.dnd ? Colors.wallAccent : Colors.fg
                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                    StyledText {
                        x: 52
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Do Not Disturb"
                        font.pixelSize: 14
                    }
                    G2Rect {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        width: 50; height: 30; radius: Theme.r(15)
                        color: root.dnd ? Colors.wallAccent : Colors.surface2
                        Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        G2Rect {
                            y: 4; width: 22; height: 22; radius: Theme.r(11)
                            x: root.dnd ? 24 : 4
                            color: root.dnd ? Colors.bg : Colors.fg
                            Behavior on x { NumberAnimation { duration: Motion.panel(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                            Behavior on color { ColorAnimation { duration: Motion.panel(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.setDnd(!root.dnd)
                    }
                }

                // ── list ──
                ListView {
                    id: groupList
                    x: 14; y: 150
                    width: parent.width - 28
                    height: parent.height - 150 - 40
                    clip: true
                    spacing: 14
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.groups

                    delegate: Column {
                        id: g
                        required property var modelData
                        readonly property bool isCollapsed: root.collapsed[modelData.key] === true
                        width: groupList.width
                        spacing: 8

                        // group header (hidden when grouping is off)
                        Item {
                            width: parent.width
                            height: root.grouping ? 22 : 0
                            visible: root.grouping

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleGroup(g.modelData.key)
                            }
                            StyledText {
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: (g.isCollapsed ? "󰅂  " : "󰅀  ") + g.modelData.app.toUpperCase()
                                color: Colors.label2
                                font.pixelSize: 11
                                font.letterSpacing: 1.5
                            }
                            StyledText {
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                text: "Clear"
                                color: grpClear.containsMouse ? Colors.wallAccent : Colors.label2
                                font.pixelSize: 11
                                Behavior on color { ColorAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                                MouseArea {
                                    id: grpClear
                                    anchors.fill: parent
                                    anchors.margins: -8
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.clearGroup(g.modelData)
                                }
                            }
                        }

                        Repeater {
                            model: g.isCollapsed ? g.modelData.items.slice(0, 1) : g.modelData.items
                            delegate: NotifCard {
                                required property var modelData
                                svc: root
                                width: g.width
                                notif: modelData
                            }
                        }

                        StyledText {
                            visible: g.isCollapsed && g.modelData.items.length > 1
                            x: 10
                            text: "+" + (g.modelData.items.length - 1) + " more"
                            color: Colors.wallAccent
                            font.pixelSize: 11
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleGroup(g.modelData.key)
                            }
                        }
                    }
                }

                // empty state
                Column {
                    anchors.centerIn: groupList
                    spacing: 10
                    visible: root.count === 0
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.dnd ? "󰂛" : "󰂚"
                        font.pixelSize: 44
                        color: Colors.label2
                        opacity: 0.5
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.dnd ? "Do Not Disturb is on" : "No notifications"
                        color: Colors.label2
                        font.pixelSize: 13
                    }
                }

                StyledText {
                    anchors { bottom: parent.bottom; bottomMargin: 16; horizontalCenter: parent.horizontalCenter }
                    text: "Esc close   \u00b7   Del clear all"
                    color: Colors.label2
                    opacity: 0.6
                    font.pixelSize: 11
                }
            }
        }
    }
}
