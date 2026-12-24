// G2Border - grouped "border" object used by G2Rect / G2ClipRect.
// A named type (instead of an anonymous QtObject) lets callers write
// `border.width: ...` and `border.color: ...`.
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
    property real width: 0
    property color color: "black"
}
