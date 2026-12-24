import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "../core"
import "../components"

// Matugen theme menu (Spacious bar chip, or: qs ipc call matugen toggle)
Scope {
    id: root

    property bool opened: false
    property string scheme: "scheme-vibrant"
    readonly property var schemes: [["Vibrant", "vibrant"], ["Spicy", "expressive"], ["Fruity", "fruit-salad"],
        ["Calm", "tonal-spot"], ["True", "fidelity"], ["Content", "content"],
        ["Rainbow", "rainbow"], ["Neutral", "neutral"], ["Mono", "monochrome"]]
    readonly property var presets: ["ember", "ocean", "forest", "sakura", "mono", "dracula", "paper"]

    property var previews: ({})         // style -> colours from the current wallpaper
    property var presetColors: ({})     // preset -> colours from theme.json
    property string note: ""
    function loadPreviews() { if (!previewer.running) { note = "Reading wallpaper colours\u2026"; previewer.running = true } }
    Process {
        id: previewer
        command: ["python3", Quickshell.shellDir + "/scripts/matugen_preview.py"]
        stdout: StdioCollector { id: previewOut }
        onExited: {
            try {
                const r = JSON.parse(previewOut.text)
                root.previews = r.styles
                root.note = r.error || ""
            } catch (e) { root.note = "Could not read the colours" }
        }
    }
    FileView {                          // new wallpaper -> new colours
        path: Quickshell.env("HOME") + "/.local/state/hypr-wallpaper/current"
        watchChanges: true
        printErrors: false
        onFileChanged: { reload(); if (root.opened) root.loadPreviews() }
    }
    FileView {
        path: Quickshell.shellDir + "/theme.json"
        onLoaded: {
            try {
                const all = JSON.parse(text()).presets, out = {}
                for (const n in all) out[n] = [all[n].onWallAccent, all[n].fg, all[n].surface2, all[n].bg]
                root.presetColors = out
            } catch (e) {}
        }
    }

    onOpenedChanged: {
        if (opened) { PanelSwitcher.open("matugen"); loadPreviews() }
        else PanelSwitcher.close("matugen")
    }
    Connections {
        target: PanelSwitcher
        function onActiveChanged() { if (PanelSwitcher.active !== "matugen" && root.opened) root.opened = false }
    }
    IpcHandler {
        target: "matugen"
        function toggle() { root.opened = !root.opened }
        function close() { root.opened = false }
    }
    FileView {
        path: Quickshell.env("HOME") + "/.local/state/hypr-wallpaper/scheme"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.scheme = text().trim() || "scheme-vibrant"
    }
    // same route as Settings > Matugen: save the style, then re-apply the current wallpaper
    function useScheme(s) {
        scheme = s
        RiceSettings.themectl(["mode", "wallpaper"])
        Quickshell.execDetached(["sh", "-c", "d=$HOME/.local/state/hypr-wallpaper; mkdir -p $d; echo \"$1\" > $d/scheme; exec bash $HOME/.config/hypr/Scripts/wallpaper-next.sh \"$(cat $d/current)\"", "sh", s])
    }

    component Txt: Text {
        color: Colors.fg
        font.family: Appearance.font
        font.pixelSize: 13
    }
    // a choice with its colours on top and its name below
    component Card: Rectangle {
        id: card
        property string label
        property var colors: []
        property bool on: false
        signal clicked()
        height: 62
        radius: Theme.r(16)
        color: Qt.alpha(Colors.fg, on ? 0.16 : area.containsMouse ? 0.12 : 0.06)
        border.width: on ? 2 : 0
        border.color: Colors.wallAccent
        scale: area.pressed ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: Motion.widget(300); easing.type: Easing.OutBack } }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            spacing: -5
            Repeater {
                model: card.colors
                Rectangle {
                    required property string modelData
                    width: 24; height: 24; radius: 12
                    color: modelData
                    border.width: 1
                    border.color: Qt.alpha(Colors.fg, 0.25)
                }
            }
        }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; y: 40; text: card.label; font.pixelSize: 11 }
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.clicked() }
    }

    component Chip: Rectangle {
        id: chip
        property string label
        property bool on: false
        signal clicked()
        height: 40
        radius: Theme.r(on ? 14 : 20)
        color: on ? Colors.wallAccent : Qt.alpha(Colors.fg, area.containsMouse ? 0.14 : 0.07)
        scale: area.pressed ? 0.93 : 1
        Behavior on radius { NumberAnimation { duration: Motion.widget(220) } }
        Behavior on color { ColorAnimation { duration: Motion.widget(220) } }
        Behavior on scale { NumberAnimation { duration: Motion.widget(300); easing.type: Easing.OutBack } }
        Txt { anchors.centerIn: parent; text: chip.label; color: chip.on ? Colors.bg : Colors.fg }
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
    }

    PanelWindow {
        id: panel
        visible: root.opened || morph.t > 0
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.opened ? bodySlot : null }
        color: "transparent"
        WlrLayershell.namespace: "quickshell:matugen"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Item {
            id: bodySlot
            x: BarSettings.slide ? parent.width - width : (parent.width - width) / 2
            y: (parent.height - height) / 2
            width: 400
            height: column.implicitHeight + 40
            Behavior on height { NumberAnimation { duration: Motion.widget(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
        }

        MorphReveal {
            id: morph
            anchors.fill: parent
            name: "matugen"
            slideFrom: "right"
            shown: root.opened
            originItem: bodySlot
            screenName: panel.screen ? panel.screen.name : ""

            SlideSurface { target: body; edge: "right" }

            Rectangle {
                id: body
                x: bodySlot.x
                y: bodySlot.y
                width: bodySlot.width
                height: bodySlot.height
                radius: Theme.r(28)
                color: BarSettings.slide ? "transparent" : Surface.fill(Colors.bg)
                focus: root.opened
                clip: true
                Keys.onEscapePressed: root.opened = false

                Column {
                    id: column
                    x: 20; y: 20
                    width: parent.width - 40
                    spacing: 12

                    Txt { text: "Theme"; font.pixelSize: 20; font.weight: Font.DemiBold }

                    Row {                     // live palette; click a colour to copy it
                        width: parent.width
                        Repeater {
                            model: [Colors.wallAccent, Colors.label2, Colors.surface2, Colors.fill3, Colors.fg]
                            Rectangle {
                                required property color modelData
                                width: column.width / 5; height: 30
                                color: modelData
                                Behavior on color { ColorAnimation { duration: Motion.widget(400) } }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["wl-copy", parent.color.toString()]) }
                            }
                        }
                    }

                    Row {
                        spacing: 8
                        Chip { width: (column.width - 8) / 2; label: "Wallpaper"; on: Theme.mode === "wallpaper"; onClicked: RiceSettings.themectl(["mode", "wallpaper"]) }
                        Chip { width: (column.width - 8) / 2; label: "Presets"; on: Theme.mode === "custom"; onClicked: RiceSettings.themectl(["mode", "custom"]) }
                    }

                    Grid {
                        visible: Theme.mode === "wallpaper"
                        columns: 3
                        spacing: 8
                        Repeater {
                            model: root.schemes
                            Card {
                                required property var modelData
                                width: (column.width - 16) / 3
                                colors: root.previews[modelData[1]] || []
                                label: modelData[0]
                                on: root.scheme === "scheme-" + modelData[1]
                                onClicked: root.useScheme("scheme-" + modelData[1])
                            }
                        }
                    }

                    Grid {
                        visible: Theme.mode === "custom"
                        columns: 3
                        spacing: 8
                        Repeater {
                            model: root.presets
                            Card {
                                required property string modelData
                                width: (column.width - 16) / 3
                                colors: root.presetColors[modelData] || []
                                label: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                                onClicked: RiceSettings.themectl(["preset", modelData])
                            }
                        }
                    }

                    Txt { visible: root.note !== "" && Theme.mode === "wallpaper"; width: parent.width; wrapMode: Text.WordWrap; text: root.note; color: Colors.label2; font.pixelSize: 11 }

                    Txt { text: "Wallpaper"; color: Colors.label2; font.pixelSize: 11 }
                    Row {
                        spacing: 8
                        Chip { width: (column.width - 16) / 3; label: "Previous"; onClicked: RiceSettings.wallpaper("--prev") }
                        Chip { width: (column.width - 16) / 3; label: "Random"; onClicked: RiceSettings.wallpaper("--random") }
                        Chip { width: (column.width - 16) / 3; label: "Next"; onClicked: RiceSettings.wallpaper("") }
                    }
                }
            }
        }
    }
}
