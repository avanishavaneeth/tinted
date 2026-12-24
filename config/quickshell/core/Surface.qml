// Surface.qml - shared surface recipe for every Quickshell panel: ONE fill opacity (Settings >
// Appearance > Transparency), one border setting and the shared shadow values.
// Only transparency, blur and shadows: no sheen, rim or highlight effects.
// Blur itself is done by the compositor (Hyprland layer rule); this file supplies the translucent
// fill that lets it show through. quickshell:stage is never a translucent surface.
pragma Singleton
import Quickshell
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Singleton {
    readonly property real alpha: BarSettings.panelAlpha
    readonly property bool dark: Theme.cBg.hslLightness < 0.5
    readonly property color border: "transparent"
    readonly property int borderWidth: 0
    readonly property bool shadows: BarSettings.shadows
    // Stays under the compositor's ignore_alpha (0.28, scripts/apply-shell-effects.sh), otherwise
    // Hyprland blurs the shadow too and draws a frosted halo. Lighter on see-through panels.
    readonly property real shadowOpacity: Math.min(0.26, BarSettings.shadowOpacity * BarSettings.panelAlpha)
    function fill(c) { return Theme.alpha(c, BarSettings.panelAlpha) }
}
