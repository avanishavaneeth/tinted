pragma Singleton
import Quickshell
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Singleton {
    property bool hubOpen: false            // Focus hub is showing: the Focus launcher steps aside
    readonly property bool stageEnabled: true
    readonly property string panel: ""
    readonly property int bandH: 0
    readonly property var focusedScreen:
        Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
}
