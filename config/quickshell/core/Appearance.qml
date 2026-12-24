// Appearance.qml - legacy spacing / type aliases.
// The canonical values now live in M3.qml (the design system); these names are kept so
// every existing panel keeps working and still follows the shared tokens.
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
    readonly property string font: "JetBrains Mono Nerd Font"
    readonly property string fontClock: font

    readonly property int fsS: M3.labelSize        // 12
    property int fsM: M3.bodySmallSize             // 13
    readonly property int fsL: M3.titleSize        // 16

    readonly property int gapS: M3.gapS            // 6
    readonly property int gapM: M3.gapM            // 10
    readonly property int gapL: M3.gapL            // 14
    readonly property int pad: M3.space4           // 16

    readonly property int radS: Math.max(0, M3.cornerM - 2)     // 10 at the default shape

    readonly property int mQuick: 130
    readonly property int mIn: 210
    readonly property int mOut: 110
    readonly property int mInScale: 320
    readonly property int mOutScale: 220
    readonly property int animMed: 210

    function clockPixelSize(base) { return base }
    function clockNudge(base) { return 0 }
}
