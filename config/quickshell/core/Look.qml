// Look.qml - the shared design language (see docs/DESIGN-SYSTEM.md).
//
// Every surface (weather card, clock drawer, Focus hub, mode dial) builds from these
// tokens, so they read as one family and follow the mode:
//   default  translucent panels (transparency + blur + shadows)
//   dnd      solid: same shapes, no transparency, no sheen
//   focus    solid, minimal
// The values themselves come from M3.qml (the design system) so there is one source.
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
    // ---- shape: big soft corners, pills for controls, discs for icons ----
    readonly property int rCard: M3.cornerXL       // cards and windows (28, same as the slide surfaces)
    readonly property int rInner: Theme.r(20)      // tiles inside a card (concentric: card - padding)
    readonly property int rChip: M3.cornerL        // small chips
    readonly property int pad: M3.cardPad          // card padding
    readonly property int gap: M3.gapM

    // ---- type: huge light numerals, tiny tracked labels, mono for data ----
    readonly property string font: Appearance.font
    readonly property int microSize: M3.microSize
    readonly property real microSpacing: M3.trackingMicro
    function micro(text, n) { return (n !== undefined ? (n < 10 ? "0" + n : n) + "  ·  " : "") + String(text).toUpperCase() }

    // ---- colour roles ----
    readonly property color ink: Theme.cFg
    readonly property color inkDim: Theme.alpha(Theme.cFg, 0.72)
    readonly property color inkFaint: Theme.alpha(Theme.cFg, 0.52)
    readonly property color accent: Colors.wallAccent
    readonly property color tonal: Theme.alpha(Theme.cFg, 0.09)        // chips, tiles on a card
    readonly property color tonalHot: Theme.alpha(Theme.cFg, 0.16)
    readonly property color pillOn: Theme.cFg                          // selected: light pill ...
    readonly property color pillOnInk: Theme.cBg                       // ... with dark text (the "THU" chip)

    // ---- surfaces ----
    // A card that follows the mode: translucent fill in default (alpha from Panel opacity),
    // fully solid in Do Not Disturb and Focus.
    readonly property color card: Surface.fill(Theme.cBg)
    readonly property color cardSolid: Theme.cBg
    readonly property bool solid: Preferences.solid
    readonly property real scrim: solid ? 0.82 : 0.5                   // full-screen overlays
}
