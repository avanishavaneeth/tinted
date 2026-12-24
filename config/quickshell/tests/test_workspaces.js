// Run: node quickshell/tests/test_workspaces.js
// core/Workspaces.js is a .pragma library file; load it as a plain script here.
const fs = require("fs"), path = require("path"), vm = require("vm")
const ctx = {}; vm.createContext(ctx)
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "core/Workspaces.js"), "utf8").replace(/^\.pragma.*$/m, ""), ctx)
const WS = ctx
let fail = 0
const eq = (n, g, w) => { const ok = JSON.stringify(g) === JSON.stringify(w); if (!ok) fail++; console.log((ok ? "PASS " : "FAIL ") + n + ": " + JSON.stringify(g) + (ok ? "" : " expected " + JSON.stringify(w))) }
const ws = (...ids) => ids.map(id => ({ id }))

// — existence, not a fixed count —
eq("no workspaces, no focus", WS.list([], [], -1), [])
eq("one workspace -> one indicator", WS.list(ws(1), [1], 1), [{ id: 1, occupied: true, focused: true }])
eq("five workspaces -> five indicators", WS.ids(WS.list(ws(1, 2, 3, 4, 5), [1, 3], 3)), [1, 2, 3, 4, 5])
eq("twelve workspaces -> twelve indicators (no cap at 10)", WS.ids(WS.list(ws(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12), [], 1)).length, 12)
eq("twenty-five workspaces -> twenty-five indicators", WS.ids(WS.list(ws(...Array.from({ length: 25 }, (_, i) => i + 1)), [], 25)).length, 25)
eq("closing workspaces shrinks the list", WS.ids(WS.list(ws(1, 4, 7), [], 4)), [1, 4, 7])

// — ordering —
eq("unordered input is sorted by id", WS.ids(WS.list(ws(5, 2, 9, 1), [], 2)), [1, 2, 5, 9])
eq("duplicate entries collapse", WS.ids(WS.list(ws(2, 2, 1), [], 2)), [1, 2])

// — occupancy is separate from existence —
eq("empty existing workspace is shown unoccupied",
  WS.list(ws(1, 2), [1], 1),
  [{ id: 1, occupied: true, focused: true }, { id: 2, occupied: false, focused: false }])
eq("occupied list only reports real toplevel workspaces",
  WS.list(ws(3, 4), [4], 3).map(w => [w.id, w.occupied]),
  [[3, false], [4, true]])

// — focused workspace —
eq("focused flag follows focusedId",
  WS.list(ws(1, 2, 3), [], 2).map(w => w.focused), [false, true, false])
eq("focused workspace missing from list is included in order",
  WS.ids(WS.list(ws(1, 5), [], 3)), [1, 3, 5])
eq("focused missing workspace is marked focused, not occupied",
  WS.list(ws(1, 5), [], 3).filter(w => w.id === 3), [{ id: 3, occupied: false, focused: true }])

// — special workspaces and garbage never appear —
eq("negative (special) ids are ignored", WS.ids(WS.list(ws(-98, 1, 2, -99), [], 1)), [1, 2])
eq("null / undefined entries are ignored", WS.ids(WS.list([null, { id: 2 }, undefined, { id: 1 }], [], 1)), [1, 2])
eq("zero and non-numeric ids are ignored", WS.ids(WS.list([{ id: 0 }, { id: "special:magic" }, { id: 3 }], [], 3)), [3])
eq("no focused workspace (-1) adds nothing", WS.ids(WS.list(ws(2, 4), [], -1)), [2, 4])

if (fail) { console.log(fail + " failed"); process.exit(1) }
console.log("all workspace tests passed")
