// NothingStyle.qml - colours for the clock widget and the drag-and-drop card chrome.
// Everything maps onto the shell theme (M3 -> Theme / Matugen), so it follows your colours.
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
    readonly property color black:   M3.surfaceContainer       // tile / face surface
    readonly property color raised:  M3.surfaceContainerHigh    // buttons sitting on a tile
    readonly property color line:    M3.outlineVariant          // empty segments, hairlines
    readonly property color red:     M3.primary                 // the accent
    readonly property color accentInk: M3.primaryText          // text/icons on the accent (not "onRed": QML reads on* as a signal handler)
    readonly property color white:   M3.surfaceText
    readonly property color dim:     M3.surfaceVariantText

    // First installed dot-matrix font ("Doto", "Ndot57"...), else the shell font.
    readonly property var candidates: ["Doto", "Ndot57", "Ndot 57", "Nothing Font (Beta)"]
    readonly property string font: {
        var have = Qt.fontFamilies()
        for (var i = 0; i < candidates.length; i++)
            if (have.indexOf(candidates[i]) >= 0) return candidates[i]
        return M3.font
    }

    // Numerals for the "just numbers" clocks: first installed Apple-ish face wins.
    readonly property var numCandidates: ["SF Pro Rounded", "SF Pro Display", "SF Pro", "Inter Display", "Inter",
                                          "Nunito", "Outfit", "Manrope", "Cantarell", "Noto Sans"]
    readonly property string numFont: {
        var have = Qt.fontFamilies()
        for (var i = 0; i < numCandidates.length; i++)
            if (have.indexOf(numCandidates[i]) >= 0) return numCandidates[i]
        return M3.font
    }

    readonly property int corner: M3.cornerXL
    readonly property int cornerS: Theme.r(18)

    function a(c, alpha) { return Qt.rgba(c.r, c.g, c.b, alpha) }
}
