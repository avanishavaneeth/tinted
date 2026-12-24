// Run: node quickshell/tests/test_clock_format.js
// core/ClockFormat.js is a .pragma library file; load it as a plain script here.
const fs = require("fs"), path = require("path"), vm = require("vm")
const ctx = {}; vm.createContext(ctx)
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "core/ClockFormat.js"), "utf8").replace(/^\.pragma.*$/m, ""), ctx)
const CF = ctx
const at = (h, m, s = 0) => new Date(2026, 0, 15, h, m, s)
const cases = [
  ["Midnight",  at(0, 0),   "12:00 AM", "00:00"],
  ["Morning",   at(9, 5),   "9:05 AM",  "09:05"],
  ["Noon",      at(12, 0),  "12:00 PM", "12:00"],
  ["Afternoon", at(15, 30), "3:30 PM",  "15:30"],
  ["Evening",   at(23, 59), "11:59 PM", "23:59"],
]
let fail = 0
const eq = (name, got, want) => { const ok = got === want; if (!ok) fail++; console.log((ok ? "PASS " : "FAIL ") + name + ": " + JSON.stringify(got) + (ok ? "" : " expected " + JSON.stringify(want))) }
for (const [n, d, t12, t24] of cases) {
  eq(n + " 12h", CF.time(d, false, false, false), t12)
  eq(n + " 24h", CF.time(d, true, false, false), t24)
  eq(n + " 24h has no AM/PM", /AM|PM/.test(CF.time(d, true, true, false)), false)
  eq(n + " 12h never hour 00", CF.hourText(d, false, true) !== "00", true)
  eq(n + " timeFromHM 12h", CF.timeFromHM(d.getHours(), d.getMinutes(), false), t12)
  eq(n + " timeFromHM 24h", CF.timeFromHM(d.getHours(), d.getMinutes(), true), t24)
}
eq("digits 24h 15:30", CF.digits(at(15, 30), true, false), "1530")
eq("digits 12h 15:30 padded", CF.digits(at(15, 30), false, true), "0330")
eq("digits 12h midnight", CF.digits(at(0, 5), false, true), "1205")
eq("seconds 12h", CF.time(at(15, 30, 7), false, true, false), "3:30:07 PM")
eq("seconds 24h", CF.time(at(0, 0, 7), true, true, false), "00:00:07")
eq("vertical 12h", CF.vertical(at(15, 30), false), "3\n30\nPM")
eq("vertical 24h", CF.vertical(at(9, 5), true), "09\n05")
eq("ampm 24h empty", CF.ampm(at(15, 30), true), "")
eq("ampm 12h", CF.ampm(at(0, 0), false), "AM")
console.log(fail ? fail + " FAILED" : "all clock tests passed")
process.exit(fail ? 1 : 0)
