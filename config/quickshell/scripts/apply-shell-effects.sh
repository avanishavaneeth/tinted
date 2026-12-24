#!/usr/bin/env bash
set -euo pipefail

# Tint's shell blur is a Hyprland layer effect. This helper keeps the Settings
# blur switch connected to the compositor. It only touches quickshell layer rules; it
# never changes Hyprland's global blur size, so windows are unaffected.
command -v hyprctl >/dev/null 2>&1 || exit 0

# Explicit list: quickshell:stage (Stage Manager) is deliberately excluded from blur.
NS='^quickshell:(bar|clipboard|clockdrawer|connection|desktopwidgets|musicwidget|focushub|quickmenu|modedial|layoutpopup|kdeconnect|matugen|notification-popups|notifications|powermenu|settings|shapedrawer|wallpaper)$'
mode="${1:-}"
value="${2:-}"
case "$mode" in
  blur)
    # Lua configs reject `hyprctl keyword`, so try `eval` first (it prints "ok" on success).
    on=false; [[ "$value" == "on" ]] && on=true
    lua="hl.layer_rule({ name = 'tint-shell-blur', match = { namespace = '$NS' }, blur = $on, ignore_alpha = 0.28, xray = false })"
    if [[ "$(hyprctl eval "$lua" 2>/dev/null)" != "ok" ]]; then
      # Replace only the Quickshell namespace rule; do not touch unrelated layers.
      hyprctl keyword layerrule "unset, match:namespace $NS" >/dev/null 2>&1 || true
      if [[ "$value" == "on" ]]; then
        hyprctl keyword layerrule "blur, match:namespace $NS" >/dev/null 2>&1 \
          || hyprctl keyword layerrule "blur, $NS" >/dev/null 2>&1 || true
        hyprctl keyword layerrule "ignore_alpha 0.28, match:namespace $NS" >/dev/null 2>&1 \
          || hyprctl keyword layerrule "ignorealpha 0.28, $NS" >/dev/null 2>&1 || true
        hyprctl keyword layerrule "xray 0, match:namespace $NS" >/dev/null 2>&1 \
          || hyprctl keyword layerrule "xray 0, $NS" >/dev/null 2>&1 || true
      fi
    fi
    # Rofi follows the same switch
    bash "$(dirname "${BASH_SOURCE[0]}")/rofi-blur.sh" apply || true
    ;;
  *)
    echo "Usage: $0 blur on|off" >&2
    exit 2
    ;;
esac
