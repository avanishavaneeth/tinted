pragma Singleton
import Quickshell
import QtQuick

Singleton {
    property color bg: "{{colors.surface.default.hex}}"
    property color fg: "{{colors.on_surface.default.hex}}"

    property color label: "{{colors.on_surface.default.hex}}"
    property color label2: "{{colors.outline.default.hex}}"

    property color onWallAccent: "{{colors.primary.default.hex}}"

    property color fill2: "{{colors.surface_container_lowest.default.hex}}"
    property color fill3: "{{colors.surface_container.default.hex}}"

    property color hairline: "{{colors.outline.default.hex}}"
    property color surface2: "{{colors.surface_container_high.default.hex}}"

    property color notchColor: "{{colors.primary.default.hex}}"

    function notchTint(value) {
        return value
    }
}
