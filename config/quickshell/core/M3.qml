// M3.qml - the Irodori design system: the ONE place that defines Material 3 tokens.
//
// Aesthetic: Google Material 3 (tonal surfaces, dynamic colour, expressive shapes and
// type scale, clear state layers) with Apple-style restraint (soft depth, generous
// whitespace, quiet typography, precise alignment). Every component in the shell reads
// these tokens so surfaces, spacing, radii, type and interaction states stay consistent
// and follow Matugen (Theme -> M3 -> Colors / Look / Surface -> panels and widgets).
//
// Text colours are named xxxText because QML treats "onXxx" as a signal handler.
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
    readonly property string font: Appearance.font

    // ---- colour roles (all derived from the Theme palette, so they follow Matugen) ----
    readonly property color surface:              Theme.cBg
    readonly property color surfaceContainerLow:  Theme.cFill2
    readonly property color surfaceContainer:     Theme.cFill3
    readonly property color surfaceContainerHigh: Theme.cSurface2
    readonly property color surfaceText:          Theme.cFg
    readonly property color surfaceVariantText:   Theme.cLabel2
    readonly property color outline:              Theme.cLabel2
    readonly property color outlineVariant:       a(Theme.cLabel2, 0.35)

    readonly property color primary:     Theme.cOnWallAccent
    readonly property color primaryText: Theme.cBg
    readonly property color primaryContainer:
        Qt.tint(Theme.cSurface2, a(Theme.cOnWallAccent, 0.30))
    readonly property color primaryContainerText: Theme.cFg
    readonly property color hairline: Theme.cHairline

    readonly property color error:     Theme.cDanger
    readonly property color errorText: Theme.cOnDanger
    readonly property color warning:   Theme.cWarning
    readonly property color success:   "#7ad69a"
    readonly property color shadow:    Theme.cShadow

    // ---- state layers (opacity of the on-surface overlay for each interaction state) ----
    readonly property real stateHover: 0.08
    readonly property real stateFocus: 0.10
    readonly property real statePressed: 0.12
    readonly property real stateDrag: 0.16
    readonly property real stateDisabled: 0.38

    // ---- shape scale (multiplied by Theme.shapeScale through Theme.r) ----
    readonly property int cornerXS: Theme.r(4)
    readonly property int cornerS: Theme.r(8)
    readonly property int cornerM: Theme.r(12)
    readonly property int cornerL: Theme.r(16)
    readonly property int cornerXL: Theme.r(28)
    readonly property int cornerXXL: Theme.r(32)

    // ---- spacing (4 px grid, 8 px keylines) ----
    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 20
    readonly property int space6: 24
    readonly property int space8: 32
    readonly property int space10: 40
    readonly property int rowPadX: 16
    readonly property int rowPadY: 10
    readonly property int rowMinHeight: 52
    readonly property int cardPad: 22
    readonly property int gapS: 6
    readonly property int gapM: 10
    readonly property int gapL: 14

    // ---- type scale ----
    readonly property int displaySize: 34
    readonly property int headlineSize: 26
    readonly property int titleLargeSize: 20
    readonly property int titleSize: 16
    readonly property int bodySize: 14
    readonly property int bodySmallSize: 13
    readonly property int labelSize: 12
    readonly property int microSize: 11
    readonly property int weightRegular: Font.Normal
    readonly property int weightMedium: Font.Medium
    readonly property int weightSemiBold: Font.DemiBold
    readonly property int weightBold: Font.Bold
    readonly property real trackingMicro: 1.8     // tiny tracked labels (Look.micro)
    readonly property real trackingLabel: 1.1     // sidebar section headers
    readonly property real trackingSection: 0.8   // group titles
    readonly property real lineBody: 1.25
    readonly property real lineTight: 1.15

    // ---- icon sizes ----
    readonly property int iconS: 16
    readonly property int iconM: 18
    readonly property int iconL: 22

    // ---- elevation: soft, downward, Apple-quiet shadows on Material surfaces ----
    // Panels apply these through MultiEffect; the user's shadow sliders scale them.
    readonly property var elevationLow:  ({ blur: 0.55, y: 6,  opacity: 0.22 })
    readonly property var elevationMid:  ({ blur: 0.85, y: 10, opacity: 0.42 })
    readonly property var elevationHigh: ({ blur: 1.00, y: 16, opacity: 0.50 })

    readonly property int grid: 8      // drag / resize snap step (px)

    function a(c, alpha) { return Qt.rgba(c.r, c.g, c.b, alpha) }
}
