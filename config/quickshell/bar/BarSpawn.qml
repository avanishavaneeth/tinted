// BarSpawn.qml - makes a panel card grow out of the compact bar and sink back into it.
//
//   Item { id: card
//          transform: [ Scale { origin.x: card.width / 2; origin.y: card.height / 2
//                               xScale: spawn.sx; yScale: spawn.sy },
//                       Translate { x: spawn.dx; y: spawn.dy } ]
//          BarSpawn { id: spawn; card: card; reveal: root.reveal } }
//
// Only active in the compact ("island") bar style. `reveal` is 0 (hidden) .. 1 (open); the
// card is drawn at the bar pill's size and position at 0 and at its own at 1. It assumes the
// panel window covers the screen (true for every panel that uses it). Panels built on
// MorphReveal use that component's own `fromBar` instead.
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

QtObject {
    id: sp
    property Item card: null
    property real reveal: 1
    property string screenName: ""

    // The bar pill's rectangle in screen coordinates, or null when not applicable.
    function origin() {
        if (BarSettings.style !== "island" || !card || card.width <= 0 || card.height <= 0) return null
        const o = PanelSwitcher.originFor("bar")
        if (!o || o.w <= 0) return null
        if (screenName && o.screen && o.screen !== screenName) return null
        return o
    }

    readonly property real k: 1 - Math.max(0, Math.min(1, reveal))
    readonly property bool active: reveal < 1 && origin() !== null
    readonly property real sx: { const o = origin(); return o ? 1 - k * (1 - Math.max(0.06, o.w / card.width)) : 1 }
    readonly property real sy: { const o = origin(); return o ? 1 - k * (1 - Math.max(0.06, o.h / card.height)) : 1 }
    readonly property real dx: { const o = origin(); return o ? k * (o.x + o.w / 2 - (card.x + card.width / 2)) : 0 }
    readonly property real dy: { const o = origin(); return o ? k * (o.y + o.h / 2 - (card.y + card.height / 2)) : 0 }
}
