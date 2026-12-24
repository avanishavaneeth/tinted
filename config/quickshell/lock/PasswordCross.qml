import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

// Centered plus/cross-shaped password entry grid.
// - Slot order is authoritative (diagram): character n lights tile n.
// - A fixed 21-slot layout is visible from the first frame; nothing expands.
// - Active and typed states change immediately without animated scale or color.
// - No looping, pulsing, spring, flashing, or movement effects are used here.
Item {
    id: root

    // ---- public API ----
    property int charCount: 0
    property bool busy: false
    property bool failed: false
    property string fontFamily: "JetBrainsMono Nerd Font"
    property real u: 1

    // ---- ordered slot model (center-origin grid coords: row, col; +row = down, +col = right) ----
    // Index 0 => character/tile 1, etc. This is the exact diagram order.
    readonly property var slots: [
        { r: 0,  c: 0  }, // 1  (center)
        { r: -1, c: -1 }, // 2
        { r: -1, c: 1  }, // 3
        { r: 1,  c: 1  }, // 4
        { r: 1,  c: -1 }, // 5
        { r: 0,  c: -2 }, // 6
        { r: -2, c: 0  }, // 7
        { r: 0,  c: 2  }, // 8
        { r: 2,  c: 0  }, // 9
        { r: 0,  c: -1 }, // 10
        { r: -1, c: 0  }, // 11
        { r: 0,  c: 1  }, // 12
        { r: 1,  c: 0  }, // 13
        { r: 0,  c: -3 }, // 14 (17-state: left arm +1)
        { r: -3, c: 0  }, // 15 (17-state: top arm +1)
        { r: 0,  c: 3  }, // 16 (17-state: right arm +1)
        { r: 3,  c: 0  }, // 17 (17-state: bottom arm +1)
        { r: 0,  c: -4 }, // 18 (21-state: left arm +1 more)
        { r: -4, c: 0  }, // 19 (21-state: top arm +1 more)
        { r: 0,  c: 4  }, // 20 (21-state: right arm +1 more)
        { r: 4,  c: 0  }  // 21 (21-state: bottom arm +1 more)
    ]

    readonly property int visibleCount: 21
    readonly property int maxSlots: 21

    // ---- layout metrics ----
    property real tileSize: 44 * u
    property real gap: 10 * u
    readonly property real step: tileSize + gap
    readonly property real extent: 4 * step + tileSize   // covers 21-state span (-4..4)

    implicitWidth: extent
    implicitHeight: extent

    Repeater {
        model: root.maxSlots

        delegate: Item {
            id: slot
            required property int index
            readonly property int n: index + 1
            readonly property var coord: root.slots[index]
            readonly property bool inLayout: n <= root.visibleCount
            readonly property bool typed: n <= root.charCount
            readonly property bool active: inLayout && !typed && (n === root.charCount + 1) && !root.busy && !root.failed
            readonly property bool nextHidden: !inLayout && (n === root.charCount + 1)

            // Position relative to grid center.
            x: (root.extent - root.tileSize) / 2 + coord.c * root.step
            y: (root.extent - root.tileSize) / 2 + coord.r * root.step
            width: root.tileSize
            height: root.tileSize

            // Fixed geometry and visibility prevent expansion or movement.
            opacity: inLayout ? 1 : 0
            scale: 1

            // ---- tile body ----
            Rectangle {
                id: plate
                anchors.centerIn: parent
                width: parent.width
                height: parent.height
                radius: Theme.r(12)
                antialiasing: true

                color: slot.typed
                       ? Theme.alpha(Theme.cOnWallAccent, 0.18)
                       : (slot.active
                          ? Theme.cOnWallAccent
                          : Theme.alpha(Theme.cSurface2, 0.28))
                border.width: Math.max(1, Math.round(1.5 * root.u))
                border.color: root.failed
                              ? Theme.alpha(Theme.cDanger, slot.active ? 0.95 : 0.45)
                              : (slot.typed
                                 ? Theme.alpha(Theme.cOnWallAccent, 0.55)
                                 : (slot.active
                                    ? Theme.cOnWallAccent
                                    : Theme.alpha(Theme.cLabel2, 0.28)))


                // Soft inner highlight for depth (themed, no hard-coded color).
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Math.max(0, parent.radius - 1)
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.alpha(Theme.cHighlight, slot.active ? 0.16 : 0.06)
                }
            }

            // ---- typed-state icon/glyph (simple dot mark) ----
            Item {
                anchors.centerIn: parent
                width: parent.width
                height: parent.height
                opacity: slot.typed ? 1 : 0
                scale: 1

                Rectangle {
                    anchors.centerIn: parent
                    width: root.tileSize * 0.28
                    height: width
                    radius: width / 2
                    color: Theme.alpha(Theme.cOnWallAccent, 0.95)
                }
            }

            // ---- active/next marker ----
            Item {
                anchors.centerIn: parent
                width: parent.width
                height: parent.height
                opacity: slot.active ? 1 : 0
                scale: 1

                Rectangle {
                    anchors.centerIn: parent
                    width: root.tileSize * 0.30
                    height: width
                    radius: width / 2
                    color: Theme.alpha(Theme.cBg, 0.92)
                }
            }

            // ---- subtle idle dot for empty (non-active) slots ----
            Rectangle {
                anchors.centerIn: parent
                width: root.tileSize * 0.12
                height: width
                radius: width / 2
                color: Theme.alpha(Theme.cLabel2, 0.35)
                opacity: (!slot.typed && !slot.active && slot.inLayout) ? 1 : 0
            }
        }
    }
}
