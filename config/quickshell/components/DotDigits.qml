// DotDigits.qml - 5x7 dot-matrix lettering, drawn from dots so no special font is needed.
//
//   DotDigits { text: "12:45"; pitch: 6 }
//
// Supports 0-9, ":" , "." , "-" and space.
import QtQuick
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Item {
    id: dd
    property string text: ""
    property real pitch: 6
    property color onColor: NothingStyle.white
    property color offColor: NothingStyle.a(NothingStyle.white, 0.10)
    // pointer position in this item's coordinates + how hot the hover is (0..1): dots swell toward it
    property real px: -1000
    property real py: -1000
    property real hot: 0

    readonly property var glyphs: ({
        "0": ["01110","10001","10011","10101","11001","10001","01110"],
        "1": ["00100","01100","00100","00100","00100","00100","01110"],
        "2": ["01110","10001","00001","00010","00100","01000","11111"],
        "3": ["11110","00001","00001","01110","00001","00001","11110"],
        "4": ["00010","00110","01010","10010","11111","00010","00010"],
        "5": ["11111","10000","11110","00001","00001","10001","01110"],
        "6": ["00110","01000","10000","11110","10001","10001","01110"],
        "7": ["11111","00001","00010","00100","01000","01000","01000"],
        "8": ["01110","10001","10001","01110","10001","10001","01110"],
        "9": ["01110","10001","10001","01111","00001","00010","01100"],
        ":": ["0","0","1","0","1","0","0"],
        ".": ["0","0","0","0","0","0","1"],
        "-": ["000","000","000","111","000","000","000"],
        " ": ["00","00","00","00","00","00","00"]
    })
    // start column of every character, and total width in cells
    readonly property var offs: {
        var o = [], n = 0
        for (var i = 0; i < text.length; i++) {
            o.push(n)
            var g = glyphs[text[i]] || glyphs[" "]
            n += g[0].length + 1
        }
        return o
    }
    readonly property int cols: {
        var n = 0
        for (var i = 0; i < text.length; i++) {
            var g = glyphs[text[i]] || glyphs[" "]
            n += g[0].length + (i < text.length - 1 ? 1 : 0)
        }
        return Math.max(1, n)
    }
    width: cols * pitch
    height: 7 * pitch

    Repeater {
        model: dd.text.length
        Item {
            id: ch
            required property int index
            readonly property var rows: dd.glyphs[dd.text[index]] || dd.glyphs[" "]
            readonly property int gcols: rows[0].length
            Repeater {
                model: ch.rows.length * ch.gcols
                Item {
                    id: cell
                    required property int index
                    readonly property int col: index % ch.gcols
                    readonly property int row: Math.floor(index / ch.gcols)
                    readonly property bool lit: ch.rows[row][col] === "1"
                    x: ((dd.offs[ch.index] || 0) + col) * dd.pitch
                    y: row * dd.pitch
                    width: dd.pitch; height: dd.pitch
                    readonly property real dist: Math.sqrt((x + width / 2 - dd.px) * (x + width / 2 - dd.px)
                                                         + (y + height / 2 - dd.py) * (y + height / 2 - dd.py))
                    scale: 1 + 0.9 * dd.hot * Math.exp(-dist * dist / (dd.pitch * dd.pitch * 30))
                    z: scale > 1.2 ? 1 : 0
                    Rectangle {
                        anchors.centerIn: parent
                        width: dd.pitch * 0.74; height: width; radius: width / 2
                        color: cell.lit ? dd.onColor : dd.offColor
                        Behavior on color { ColorAnimation { duration: Motion.ms(260) } }
                        scale: cell.lit ? 1 : 0.82
                        Behavior on scale { NumberAnimation { duration: Motion.ms(260)
                            easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }
                    }
                }
            }
        }
    }
}
