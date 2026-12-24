.pragma library
// BarPosition.js - the one place that decides which bar edges are legal.
//
//   Spacious bar (style "full")   top | bottom | left | right
//   Compact bar  (style "island") top | bottom only
//
// Compact and Spacious remember their own position (bar.json: `position` for Spacious,
// `compactPosition` for Compact), so switching style never moves the other one. If a saved
// Compact position is not legal (an old config with "left" / "right", or garbage), the
// nearest horizontal edge is used: left -> top, right -> bottom. The rule lives here so it
// can be unit-tested outside Quickshell (tests/test_bar_position.js).

// Clockwise order: top -> right -> bottom -> left -> top (also the order Settings > Bar lists them).
var FULL = ["top", "right", "bottom", "left"]
var COMPACT = ["top", "bottom"]

function isFull(v) { return FULL.indexOf(v) >= 0 }
function isCompact(v) { return v === "top" || v === "bottom" }

// Anything that is not a legal compact edge becomes the nearest horizontal edge.
//   right -> bottom (it was on the right side), everything else -> top
function compactEdge(v) {
    if (isCompact(v)) return v
    return v === "right" ? "bottom" : "top"
}

// Full-edge sanitising for the Spacious bar: unknown values fall back to "top".
function fullEdge(v) { return isFull(v) ? v : "top" }

// Next edge when the user cycles the bar position.
//   Compact cycles top <-> bottom; Spacious cycles top -> right -> bottom -> left -> top.
function next(style, current) {
    if (style === "island") return compactEdge(current) === "top" ? "bottom" : "top"
    var list = FULL, i = list.indexOf(current)
    return list[(i + 1) % list.length]
}

// Resolve what bar.json should contain on load.
//   raw        the file text as loaded (used to detect a missing compactPosition)
//   full       loaded `position`
//   compact    loaded `compactPosition`
//   legacy     when compactPosition is missing, the edge to migrate from (the old shared position)
// Returns { full, compact, changed }. `changed: true` means the caller should write it back.
function sanitize(raw, full, compact, legacy) {
    var outFull = fullEdge(full)
    var changed = outFull !== full
    var hasCompact = typeof raw === "string" && raw.indexOf("\"compactPosition\"") >= 0
    var outCompact
    if (!hasCompact) {
        // First run with independent positions: the old config had one shared position.
        outCompact = compactEdge(legacy !== undefined ? legacy : full)
        changed = true
    } else {
        outCompact = compactEdge(compact)
        if (outCompact !== compact) changed = true
    }
    return { full: outFull, compact: outCompact, changed: changed }
}
