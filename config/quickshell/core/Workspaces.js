.pragma library
// Workspaces.js - decides which Hyprland workspaces the bar shows.
//
// Policy (the one place that defines it, unit-tested in tests/test_workspaces.js):
//   * Show every existing regular workspace (numeric id > 0), ordered by id.
//   * Special / scratchpad workspaces (negative ids, "special:...") are never shown.
//   * Occupancy comes from real toplevels, not from existence: an existing workspace with
//     no windows is still shown and flagged `occupied: false` so the bar can dim it.
//   * The focused workspace is always included, even if Hyprland has not listed it yet
//     (for example right after it was created).
//   * Nothing is pre-allocated: one existing workspace -> one indicator, five -> five,
//     twenty -> twenty. Creating or closing workspaces changes the list reactively.
//
// Inputs are plain JS values so the rules can be tested outside Quickshell:
//   workspaces  [{ id }]   Hyprland.workspaces.values
//   occupied    [id]       workspace ids that hold at least one toplevel
//   focusedId   number     Hyprland.focusedWorkspace.id (-1 when unknown)
// Returns [{ id, occupied, focused }] sorted by id.

function list(workspaces, occupied, focusedId) {
    var out = []
    var seen = {}
    var occ = occupied || []
    var fid = Number(focusedId)
    var src = workspaces || []
    for (var i = 0; i < src.length; i++) {
        var w = src[i]
        if (w === null || w === undefined) continue
        var id = Number(w.id)
        if (!(id > 0) || !isFinite(id) || seen[id]) continue
        seen[id] = true
        out.push({ id: id, occupied: occ.indexOf(id) >= 0, focused: id === fid })
    }
    if (fid > 0 && !seen[fid]) out.push({ id: fid, occupied: occ.indexOf(fid) >= 0, focused: true })
    out.sort(function (a, b) { return a.id - b.id })
    return out
}

// Ids of the indicators that should exist, in order (handy for tests and diffs).
function ids(items) {
    var out = []
    for (var i = 0; i < (items || []).length; i++) out.push(items[i].id)
    return out
}

// Command that runs a Hyprland dispatcher on both config flavours: try the Lua form
// (hl.dsp.*) and fall back to the classic "name args" form when it is not accepted.
function dispatchCommand(lua, name, args) {
    return ["sh", "-c", 'r=$(hyprctl dispatch "$1" 2>&1); [ "$r" = ok ] || hyprctl dispatch "$2" "$3"',
            "sh", lua, name, String(args)]
}
function focusCommand(id) {
    return dispatchCommand("hl.dsp.focus({ workspace = " + Number(id) + " })", "workspace", Number(id))
}
