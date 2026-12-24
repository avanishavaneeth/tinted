// SlideSurface.qml - the Pop look for any panel: put it next to (before) a card that touches a
// screen edge and it draws that card's surface flowing out of the edge. `pad` adds a margin
// around content that has no surface of its own.
import QtQuick
import QtQuick.Effects
import "../core"

DockShape {
    id: p
    required property Item target
    property real pad: 0
    property real extra: 0        // more surface on the far side, for captions under the content

    visible: Motion.dock > 0 && target.visible
    opacity: target.opacity * Motion.dock
    bodyWidth: target.width + (side ? pad : pad * 2)
    bodyHeight: target.height + (pad * 2 + extra)
    x: edge === "left" ? target.x : edge === "right" ? target.x - pad : target.x - pad - shoulder
    y: side ? target.y - pad - shoulder : target.y - pad
    color: Surface.fill(Theme.cBg)
    shoulder: 22
    radius: Theme.r(28)

    layer.enabled: BarSettings.shadows && visible
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: "#000000"
        shadowOpacity: Surface.shadowOpacity
        shadowBlur: BarSettings.shadowSize
        shadowVerticalOffset: p.edge === "bottom" ? -BarSettings.shadowLength : BarSettings.shadowLength
        autoPaddingEnabled: true
    }
}
