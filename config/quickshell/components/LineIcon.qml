// LineIcon.qml - a thin outlined icon (Lucide style) tinted to any colour.
//   LineIcon { name: "folder"; color: Theme.cFg; size: 26 }
// Icons are white-stroke SVGs in assets/icons/; the tint is applied with MultiEffect so one
// file serves every theme. Add an icon by dropping name.svg (24x24 viewBox, stroke only) there.
import Quickshell
import QtQuick
import QtQuick.Effects
import "../core"
import "../components"
import "../bar"
import "../panels"
import "../focus"
import "../widgets"
import "../stage"
import "../lock"

Item {
    id: ic
    property string name: ""
    property color color: "white"
    property real size: 26
    width: size
    height: size

    Image {
        id: img
        anchors.fill: parent
        visible: false
        source: ic.name === "" ? "" : "file://" + Quickshell.shellDir + "/assets/icons/" + ic.name + ".svg"
        sourceSize: Qt.size(ic.size * 2, ic.size * 2)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
    MultiEffect {
        anchors.fill: img
        source: img
        colorization: 1.0
        colorizationColor: ic.color
    }
}
