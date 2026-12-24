#!/usr/bin/env bash
# Moves the system off Waybar for good. Safe to run twice. Nothing is deleted:
# your Waybar folder is moved to a dated backup.
#   remove-waybar.sh              stop Waybar, back up ~/.config/waybar, clean leftovers
#   remove-waybar.sh --uninstall  also remove the package (Arch: pacman -Rns waybar)
set -uo pipefail
say() { printf '  %s\n' "$*"; }

echo "Removing Waybar"
pkill -x waybar 2>/dev/null && say "stopped running Waybar" || say "Waybar was not running"

if [[ -d "$HOME/.config/waybar" ]]; then
    dest="$HOME/.config/waybar.removed-$(date +%Y%m%d-%H%M%S)"
    mv "$HOME/.config/waybar" "$dest" && say "moved ~/.config/waybar -> $dest"
fi
rm -f "$HOME/.cache/waybar-window-clock" "$XDG_RUNTIME_DIR/waybar-nobattery.jsonc" 2>/dev/null

# the OBS helper the bar uses now lives with the shell; its python venv stays where it was
[[ -x "$HOME/.local/share/waybar-obs/venv/bin/python" ]] && say "OBS venv found, the bar keeps using it"

# anything left that still points at Waybar
hits=$(grep -rIl -i waybar "$HOME/.config/hypr" "$HOME/.config/matugen" "$HOME/.config/quickshell" 2>/dev/null | grep -v '\.removed-' || true)
if [[ -n "$hits" ]]; then say "still mentions waybar (check these):"; sed 's/^/      /' <<<"$hits"; else say "no config mentions Waybar any more"; fi

if [[ "${1:-}" == "--uninstall" ]]; then
    if command -v pacman >/dev/null; then sudo pacman -Rns --noconfirm waybar && say "waybar package removed"
    else say "no pacman here, remove the waybar package with your package manager"; fi
fi

command -v hyprctl >/dev/null && hyprctl reload >/dev/null 2>&1 && say "Hyprland reloaded"
pgrep -x quickshell >/dev/null || (setsid -f qs -c "$HOME/.config/quickshell" >/dev/null 2>&1 && say "started Quickshell")
echo "Done."
