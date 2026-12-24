// PanelSwitcher.qml — one source of truth for "which panel is open".
//
// Every Quickshell panel (music, wallpaper picker, clock, power menu…) asks
// this singleton to open/close instead of flipping its own bool. Only one
// panel is open at a time, and when you open B while A is open, A is told to
// leave and B is told where A was, so B can grow out of A (see MorphReveal).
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
    id: sw

    // Name of the open panel ("" = none).
    property string active: ""
    // Panel that was open right before `active` (only set on a hand-off,
    // cleared on a plain close). MorphReveal reads it to grow out of it.
    property string previous: ""
    // name -> { x, y, w, h, screen } in screen coordinates.
    property var rects: ({})

    // Emitted BEFORE `active` changes, so the outgoing panel can publish its
    // exact rect while it is still fully on screen.
    signal aboutToSwitch(string from, string to)

    function isOpen(name) { return active === name }

    function open(name) {
        if (active === name) return
        if (active !== "") aboutToSwitch(active, name)
        previous = active
        active = name
    }

    function close(name) {
        if (active !== name) return
        previous = ""
        active = ""
    }

    function toggle(name) { active === name ? close(name) : open(name) }
    function closeAll() { previous = ""; active = "" }

    function register(name, rect) { rects[name] = rect }
    function originFor(name) { return rects[name] }
}
