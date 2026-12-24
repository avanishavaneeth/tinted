.pragma library
// ClockFormat.js - the only place in the shell that turns a time into text.
//
// Why this exists: Qt's Qt.formatDateTime() treats "h" / "hh" as a 24-hour
// field unless the same format string also contains "AP"/"ap". Building a
// 12-hour clock from "hh:mm" (no AP) therefore silently shows 15:30 instead of
// 3:30. Everything here works from the numeric hour, so the output never
// depends on locale or on Qt's format-string rules. It is plain JS, so it is
// unit-tested outside Quickshell (tests/test_clock_format.js).

function pad2(n) { return (n < 10 ? "0" : "") + n }

// 0..23 -> 12..1..11 (midnight and noon are 12, never 0)
function hour12(h) { return h % 12 === 0 ? 12 : h % 12 }

function meridiem(h) { return h >= 12 ? "PM" : "AM" }

// 24-hour: "00".."23". 12-hour: "12","1".."11" (padded when pad is true).
function hourText(date, use24, pad) {
    var h = date.getHours()
    if (use24) return pad2(h)
    var h12 = hour12(h)
    return pad ? pad2(h12) : String(h12)
}

function minuteText(date) { return pad2(date.getMinutes()) }
function secondText(date) { return pad2(date.getSeconds()) }

// AM/PM suffix, or "" in 24-hour mode (never show AM/PM there).
function ampm(date, use24) { return use24 ? "" : meridiem(date.getHours()) }

// "15:30" / "3:30 PM". withSeconds adds ":ss". padHour keeps "03:30 PM".
function time(date, use24, withSeconds, padHour) {
    var s = hourText(date, use24, padHour) + ":" + minuteText(date)
    if (withSeconds) s += ":" + secondText(date)
    if (!use24) s += " " + meridiem(date.getHours())
    return s
}

// Same as time() but without the AM/PM suffix (drawn separately by some faces).
function clockOnly(date, use24, withSeconds, padHour) {
    var s = hourText(date, use24, padHour) + ":" + minuteText(date)
    if (withSeconds) s += ":" + secondText(date)
    return s
}

// Four digits for digit-by-digit faces, e.g. "1530" / "0330" (padded 12-hour).
function digits(date, use24, padHour) {
    return hourText(date, use24, use24 || padHour) + minuteText(date)
}

// Hour + minute stacked on two lines for the vertical bar.
function vertical(date, use24) {
    return hourText(date, use24, false) + "\n" + minuteText(date)
        + (use24 ? "" : "\n" + meridiem(date.getHours()))
}

// For a time given as numbers (reminders, day scrubber, world clock).
function timeFromHM(h, m, use24) {
    if (use24) return pad2(h) + ":" + pad2(m)
    return hour12(h) + ":" + pad2(m) + " " + meridiem(h)
}
