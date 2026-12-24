import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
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

    property bool locked: false
    property string password: ""
    property int failTick: 0
    property string wallpaper: ""

    // qs ipc call lock lock   (same name your power menu, clock drawer and hypridle already use)
    IpcHandler {
        target: "lock"
        function lock(): void { root.locked = true }
    }

    // Colours come straight from your Theme singleton (theme.json + the matugen
    // theme.wallpaper.json), so the lock screen always matches the rest of the shell.
    // The wallpaper path is written by ~/.local/bin/wallpaper-sync.
    FileView {
        path: Quickshell.env("HOME") + "/.cache/wallpaper/path"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const nextWallpaper = text().trim()
            if (nextWallpaper.length > 0 && nextWallpaper !== root.wallpaper)
                root.wallpaper = nextWallpaper
        }
    }

    PamContext {
        id: pam
        // NixOS sets RICE_PAM_SERVICE (see nix/module.nix); elsewhere use the bundled file.
        config: Quickshell.env("RICE_PAM_SERVICE") || "password.conf"
        configDirectory: Quickshell.env("RICE_PAM_SERVICE") ? "/etc/pam.d" : Quickshell.shellDir + "/pam"
        onPamMessage: { if (responseRequired) respond(root.password) }
        onCompleted: result => {
            if (result === PamResult.Success) {
                // Unlock immediately. No animated fade or movement is played.
                root.locked = false
                content.clear()
            } else {
                root.failTick++
            }
            root.password = ""
        }
    }



    WlSessionLock {
        locked: root.locked

        WlSessionLockSurface {
            color: Theme.cBg

            Image {
                id: lockWallpaper
                anchors.fill: parent
                source: root.wallpaper
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 0.82
                    blurMax: 28
                }
            }

            // A steady, darkened veil keeps text legible over bright wallpapers.
            Rectangle {
                anchors.fill: parent
                color: Theme.alpha(Theme.cBg, 0.42)
            }

            Content {
                id: content
                anchors.fill: parent
                userName: Quickshell.env("USER")
                busy: pam.active
                onSubmitted: pw => {
                    root.password = pw
                    content.clear()
                    if (!pam.start()) {
                        root.password = ""
                        root.failTick++
                    }
                }
                Component.onCompleted: focusInput()
            }

            Connections {
                target: root
                function onFailTickChanged() { content.showFailure(); content.focusInput() }
                function onLockedChanged() {
                    if (root.locked) {
                        content.clear()
                        content.focusInput()
                    }
                }
            }
        }
    }
}
