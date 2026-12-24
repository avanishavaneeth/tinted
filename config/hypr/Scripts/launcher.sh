#!/usr/bin/env bash
# launcher.sh -- one entry point for "open the launcher", so the mode decides what appears.
#
#   launcher.sh drun      apps          (SUPER + SPACE)
#   launcher.sh run       run a command (SUPER + SHIFT + SPACE)
#   launcher.sh search    web search    (SUPER + ALT + SPACE)
#
# Default and Zen mode: Rofi, exactly as before.
# Focus mode: Rofi is never started. The Focus launcher (Quickshell) opens instead: apps in a
# dial plus a search box that also searches the web.
#
# The mode is read from the file modectl.py writes (mode-state.json); nothing here changes it.
set -u

STATE="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/mode-state.json"
kind="${1:-drun}"

in_focus() { [ -r "$STATE" ] && grep -q '"mode": *"focus"' "$STATE"; }

if in_focus; then
  case "$kind" in
    search) exec qs ipc call focus search ;;
    *)      exec qs ipc call focus toggle ;;
  esac
fi

# Rofi follows the shell's Transparency / Blur / Panel opacity settings (quickshell/scripts/rofi-blur.sh).
BLUR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/scripts/rofi-blur.sh"
THEME_STR=""
if [ -x "$BLUR" ]; then "$BLUR" apply; THEME_STR="$("$BLUR" theme-str)"; fi

case "$kind" in
  run)    exec rofi -show run -theme-str "$THEME_STR" ;;
  search) exec rofi -show web-search -modi "web-search:$HOME/.config/rofi/scripts/web-search" -theme "$HOME/.config/rofi/web-search.rasi" -theme-str "$THEME_STR" ;;
  *)      exec rofi -show drun -show-icons -theme-str "$THEME_STR" ;;
esac
