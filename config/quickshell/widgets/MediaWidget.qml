// MediaWidget.qml - now playing, Material 3 Expressive style.
//
//   Cover        morphs its corner radius with play state, hover shows a play/pause scrim,
//                scales in softly when the track changes
//   Text         slides up and fades in on track change
//   Progress     M3 slider: active/inactive track split by a gap, pill handle, click or drag to seek
//   Buttons      state layers (hover/press), shape morph on press, play button morphs while playing
//   Equaliser    small three-bar badge on the cover while playing
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris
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

    // ---- state --------------------------------------------------------------------------------
    readonly property var player: {
        var list = Mpris.players.values
        for (var i = 0; i < list.length; i++)
            if (list[i].isPlaying) return list[i]
        return list.length > 0 ? list[0] : null
    }
    readonly property bool playing: player !== null && player.isPlaying
    readonly property real ratio:
        player && player.lengthSupported && player.length > 0
            ? Math.max(0, Math.min(1, player.position / player.length)) : 0
    readonly property string trackKey: player ? (player.trackTitle + "|" + player.trackArtist) : ""

    readonly property real pad: 16
    readonly property real art: height - pad * 2

    function fmt(sec) {
        var s = Math.max(0, Math.floor(sec))
        var m = Math.floor(s / 60)
        var r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    Timer {
        interval: 1000; repeat: true
        running: w.playing
        onTriggered: w.player.positionChanged()
    }

    // ---- reusable control button --------------------------------------------------------------
    component ControlButton: Rectangle {
        id: b
        property string glyph: ""
        property bool filled: false
        property real restRadius: Theme.circle(height)
        property real pressRadius: Theme.r(height / 3)
        signal activated()

        readonly property color content: filled ? M3.primaryText : M3.surfaceText

        radius: ma.pressed ? pressRadius : restRadius
        color: filled ? M3.primary : M3.surfaceContainerHigh
        opacity: enabled ? 1 : 0.38
        scale: ma.pressed ? 0.94 : (ma.containsMouse ? 1.06 : 1)

        Behavior on scale  { NumberAnimation { duration: Motion.widget(260)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        Behavior on radius { NumberAnimation { duration: Motion.widget(260)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        Behavior on opacity { NumberAnimation { duration: Motion.widget(150) } }

        // state layer: 8% on hover, 12% on press
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: b.content
            opacity: ma.pressed ? 0.12 : (ma.containsMouse ? 0.08 : 0)
            Behavior on opacity { NumberAnimation { duration: Motion.widget(120) } }
        }

        Text {
            id: icon
            anchors.centerIn: parent
            text: b.glyph
            font.family: M3.font; font.pixelSize: 16
            color: b.content

            // glyph pops in when it changes (play <-> pause)
            onTextChanged: pop.restart()
            ParallelAnimation {
                id: pop
                NumberAnimation { target: icon; property: "scale"; from: 0.55; to: 1; duration: Motion.widget(280)
                    easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                NumberAnimation { target: icon; property: "opacity"; from: 0; to: 1; duration: Motion.widget(140) }
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: b.activated()
        }
    }

    // ---- cover --------------------------------------------------------------------------------
    // 0 -> 1 whenever the track changes; drives a soft scale + fade of the artwork
    property real swap: 1
    onTrackKeyChanged: swapAnim.restart()
    NumberAnimation { id: swapAnim; target: w; property: "swap"; from: 0; to: 1; duration: Motion.widget(520)
        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }

    ClippingRectangle {
        id: cover
        x: w.pad; y: w.pad
        width: w.art; height: w.art
        // shape morph: softer square while paused, rounder while playing
        radius: w.playing ? M3.cornerXL : M3.cornerL
        color: M3.surfaceContainerHigh
        scale: coverArea.pressed ? 0.97 : (coverArea.containsMouse ? 1.02 : 1)

        Behavior on radius { NumberAnimation { duration: Motion.widget(420)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
        Behavior on scale  { NumberAnimation { duration: Motion.widget(260)
            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }

        Item {
            anchors.fill: parent
            scale: 0.94 + 0.06 * w.swap
            opacity: 0.25 + 0.75 * w.swap

            Image {
                anchors.fill: parent
                source: w.player ? w.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.widget(300) } }
            }
            Text {
                anchors.centerIn: parent
                visible: !w.player || w.player.trackArtUrl === ""
                text: "\uf001"
                font.family: M3.font; font.pixelSize: w.art * 0.35
                color: M3.surfaceVariantText
            }
        }

        // hover scrim with play / pause glyph
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: coverArea.containsMouse ? 0.32 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.widget(180) } }
            Text {
                anchors.centerIn: parent
                text: w.playing ? "\uf04c" : "\uf04b"
                font.family: M3.font; font.pixelSize: 22
                color: "white"
                opacity: coverArea.containsMouse ? 1 : 0
                scale: coverArea.containsMouse ? 1 : 0.7
                Behavior on opacity { NumberAnimation { duration: Motion.widget(180) } }
                Behavior on scale { NumberAnimation { duration: Motion.widget(260)
                    easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
            }
        }

        // equaliser badge
        Rectangle {
            id: eq
            anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
            width: eqRow.width + 14; height: 24; radius: Theme.circle(height)
            color: M3.surfaceContainerHigh
            opacity: w.playing && !coverArea.containsMouse ? 0.95 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Motion.widget(200) } }

            Row {
                id: eqRow
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: 3
                    Item {
                        id: eqBar
                        required property int index
                        width: 3; height: 12
                        property real lvl: 0.3
                        Rectangle {
                            width: parent.width; radius: Theme.r(1.5)
                            height: 3 + eqBar.lvl * 9
                            anchors.bottom: parent.bottom
                            color: M3.primary
                        }
                        SequentialAnimation on lvl {
                            running: w.playing
                            loops: Animation.Infinite
                            NumberAnimation { to: 1;   duration: Motion.widget(360 + eqBar.index * 120); easing.type: Easing.InOutQuad }
                            NumberAnimation { to: 0.2; duration: Motion.widget(420 + eqBar.index * 80);  easing.type: Easing.InOutQuad }
                            NumberAnimation { to: 0.7; duration: Motion.widget(300 + eqBar.index * 90);  easing.type: Easing.InOutQuad }
                        }
                    }
                }
            }
        }

        MouseArea {
            id: coverArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { if (w.player && w.player.canTogglePlaying) w.player.togglePlaying() }
        }
    }

    // ---- text + controls ----------------------------------------------------------------------
    Item {
        id: side
        anchors { left: cover.right; right: parent.right; top: parent.top; bottom: parent.bottom
                  leftMargin: 20; rightMargin: 20; topMargin: w.pad; bottomMargin: w.pad }

        // title + artist: slide up and fade in on track change
        Column {
            id: texts
            width: parent.width
            spacing: 2
            property real slide: 0
            Connections { target: w; function onTrackKeyChanged() { slideAnim.restart() } }
            NumberAnimation { id: slideAnim; target: texts; property: "slide"; from: 1; to: 0; duration: Motion.widget(560)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }

            Text {
                width: parent.width; elide: Text.ElideRight
                text: w.player ? (w.player.trackTitle || "Unknown title") : "Nothing playing"
                font.family: M3.font; font.pixelSize: 16; font.weight: Font.Medium
                color: M3.surfaceText
                transform: Translate { y: texts.slide * 14 }
                opacity: 1 - texts.slide
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                text: w.player ? w.player.trackArtist : ""
                font.family: M3.font; font.pixelSize: 12
                color: M3.surfaceVariantText
                transform: Translate { y: texts.slide * 20 }
                opacity: 1 - texts.slide
            }
        }

        // controls
        Row {
            id: controls
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            spacing: 8

            ControlButton {
                width: 44; height: 40
                glyph: "\uf048"
                enabled: w.player !== null && w.player.canGoPrevious
                onActivated: w.player.previous()
            }
            ControlButton {
                width: 64; height: 44
                filled: true
                // morphs between pill and rounded square with play state
                restRadius: w.playing ? Theme.r(height / 3) : Theme.circle(height)
                pressRadius: Theme.r(height / 4)
                glyph: w.playing ? "\uf04c" : "\uf04b"
                enabled: w.player !== null && w.player.canTogglePlaying
                onActivated: w.player.togglePlaying()
            }
            ControlButton {
                width: 44; height: 40
                glyph: "\uf051"
                enabled: w.player !== null && w.player.canGoNext
                onActivated: w.player.next()
            }
        }

        // progress: M3 slider with split track + pill handle
        Item {
            id: track
            anchors { left: parent.left; right: parent.right
                      bottom: controls.top; bottomMargin: 10 }
            height: 34

            readonly property bool hot: seek.containsMouse || seek.pressed
            readonly property real trackH: hot ? 8 : 6
            readonly property real gap: 6
            // handle centre in px; glides linearly between 1 s position ticks
            property real px: width * w.ratio
            Behavior on px { enabled: !seek.pressed
                NumberAnimation { duration: Motion.widget(900); easing.type: Easing.Linear } }

            Item {
                id: bar
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 20

                // inactive (right of handle)
                Rectangle {
                    x: Math.min(parent.width, track.px + track.gap)
                    width: Math.max(0, parent.width - x)
                    height: track.trackH; radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: M3.surfaceContainerHigh
                    Behavior on height { NumberAnimation { duration: Motion.widget(220)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                }
                // active (left of handle)
                Rectangle {
                    width: Math.max(0, track.px - track.gap)
                    height: track.trackH; radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: M3.primary
                    visible: width > 0
                    Behavior on height { NumberAnimation { duration: Motion.widget(220)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                }
                // handle
                Rectangle {
                    width: seek.pressed ? 2 : 4
                    height: track.hot ? 20 : 16
                    radius: width / 2
                    x: track.px - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: M3.primary
                    Behavior on width  { NumberAnimation { duration: Motion.widget(160) } }
                    Behavior on height { NumberAnimation { duration: Motion.widget(220)
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }
                }
            }

            // elapsed / total
            Text {
                anchors { left: parent.left; bottom: parent.bottom }
                text: w.player ? w.fmt(w.player.position) : "0:00"
                font.family: M3.font; font.pixelSize: 11
                color: M3.surfaceVariantText
            }
            Text {
                anchors { right: parent.right; bottom: parent.bottom }
                text: w.player && w.player.lengthSupported ? w.fmt(w.player.length) : "--:--"
                font.family: M3.font; font.pixelSize: 11
                color: M3.surfaceVariantText
            }

            MouseArea {
                id: seek
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: bar.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                function go(mx) {
                    if (w.player && w.player.canSeek && w.player.lengthSupported)
                        w.player.position = Math.max(0, Math.min(1, mx / width)) * w.player.length
                }
                onPressed: m => go(m.x)
                onPositionChanged: m => { if (pressed) go(m.x) }
            }
        }
    }
}
