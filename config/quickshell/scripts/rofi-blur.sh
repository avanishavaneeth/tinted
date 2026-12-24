#!/usr/bin/env bash
# rofi-blur.sh - connects Rofi to the shell's transparency + blur settings.
#
#   rofi-blur.sh apply       set Hyprland's layer rule for Rofi (blur on / off) to match the shell
#   rofi-blur.sh theme-str   print the Rofi theme override for the window fill (see-through or solid)
#   rofi-blur.sh status      print what it would do:  blur=on|off alpha=0.82
#
# Rofi follows the same switches as every Quickshell panel:
#   Settings > Transparency & Effects > Transparency   (bar.json "transparent")
#   Settings > Transparency & Effects > Blur           (bar.json "blur")
#   Settings > Transparency & Effects > Panel opacity  (preferences.json "panelOpacity")
#   Do Not Disturb and Focus mode: solid, no blur      (mode-state.json "uiMode")
#
# launcher.sh runs `apply` and adds `theme-str` to every Rofi launch, so a change in Settings
# shows up the next time Rofi opens. Only the layer rule for the namespace "rofi" is touched;
# Hyprland's global blur and window rules are never changed.
#
# Test / dry-run:  IRODORI_SHELL_DIR=/path/to/quickshell  ROFI_BLUR_DRY=1 rofi-blur.sh apply
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="${IRODORI_SHELL_DIR:-$(dirname "$HERE")}"
ROFI_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rofi"
NS='^rofi$'

# blur=on|off  alpha=0.00-1.00  bg=rrggbb
read_state() {
  python3 - "$SHELL_DIR" "$ROFI_DIR" <<'PY'
import json, re, sys
shell, rofi = sys.argv[1], sys.argv[2]
def load(name):
    try:
        with open(f"{shell}/{name}") as f: return json.load(f)
    except Exception: return {}
bar, prefs, mode = load("bar.json"), load("preferences.json"), load("mode-state.json")
ui = str(mode.get("overrides", {}).get("uiMode", "default"))
solid = ui in ("dnd", "focus", "zen")
transparent = bar.get("transparent", True) and not solid
blur = bar.get("blur", True) and transparent
try: alpha = max(0.3, min(1.0, float(prefs.get("panelOpacity", 82)) / 100)) if transparent else 1.0
except Exception: alpha = 0.82
bg = "0f141c"
try:
    m = re.search(r"bg-col:\s*#([0-9a-fA-F]{6})", open(f"{rofi}/colors.rasi").read())
    if m: bg = m.group(1)
except Exception: pass
print(f"blur={'on' if blur else 'off'} alpha={alpha:.2f} bg={bg}")
PY
}

field() { printf '%s\n' "$STATE" | tr ' ' '\n' | sed -n "s/^$1=//p"; }
STATE="$(read_state)"

hl() {  # run (or just print, when dry) one layer rule
  if [ -n "${ROFI_BLUR_DRY:-}" ]; then echo "layerrule $1"; return; fi
  local lua
  case "$1" in
    unset) lua="blur = false" ;;
    blur) lua="blur = true" ;;
    "ignore_alpha "*) lua="ignore_alpha = ${1#* }" ;;
    "xray "*) lua="xray = false" ;;
  esac
  [ "$(hyprctl eval "hl.layer_rule({ match = { namespace = '$NS' }, $lua })" 2>/dev/null)" = "ok" ] && return
  hyprctl keyword layerrule "$1, match:namespace $NS" >/dev/null 2>&1 \
    || hyprctl keyword layerrule "$1, $NS" >/dev/null 2>&1 || true
}

case "${1:-}" in
  apply)
    if [ -z "${ROFI_BLUR_DRY:-}" ]; then command -v hyprctl >/dev/null 2>&1 || exit 0; fi
    hl "unset"
    if [ "$(field blur)" = "on" ]; then hl "blur"; hl "ignore_alpha 0.18"; hl "xray 0"; fi
    ;;
  theme-str)
    a="$(field alpha)"; bg="$(field bg)"
    printf 'window { background-color: #%s%02x; }\n' "$bg" "$(python3 -c "print(round(float('$a')*255))")"
    ;;
  status)
    printf 'blur=%s alpha=%s\n' "$(field blur)" "$(field alpha)"
    ;;
  *)
    echo "Usage: $0 apply|theme-str|status" >&2; exit 2 ;;
esac
