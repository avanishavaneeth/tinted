#!/usr/bin/env bash
# Copy the dotfiles into ~/.config (NixOS or Arch). Anything replaced is backed up.
#   ./install.sh            install
#   ./install.sh --dry-run  only list what would happen
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
conf="${XDG_CONFIG_HOME:-$HOME/.config}"
backup="$HOME/.config-backup-$(date +%Y%m%d-%H%M%S)"
dry=0; [[ "${1:-}" == --dry-run ]] && dry=1
[[ $EUID -ne 0 ]] || { echo "Run as your normal user, not with sudo." >&2; exit 1; }

for src in "$repo"/config/*/; do
  name=$(basename "$src"); dest="$conf/$name"
  if (( dry )); then echo "would install $dest"; continue; fi
  if [[ -e "$dest" || -L "$dest" ]]; then
    mkdir -p "$backup"; mv "$dest" "$backup/$name"
  fi
  mkdir -p "$conf"; cp -r "$src" "$dest"; chmod -R u+w "$dest"
  # fill in your home directory
  { grep -rlI '__HOME__' "$dest" || true; } | while IFS= read -r f; do
    sed -i "s|__HOME__|$HOME|g" "$f"
  done
  # keep private and machine-specific files from the old install
  for keep in quickshell/secrets.json fish/fish_variables; do
    [[ $keep == "$name"/* && -f "$backup/$keep" ]] && cp "$backup/$keep" "$conf/$keep"
  done
  echo "installed $dest"
done
(( dry )) && exit 0

# USB sticks (FAT/exFAT) drop the executable bit, so set it here.
find "$conf/hypr" "$conf/quickshell/scripts" "$conf/rofi/scripts" "$conf/matugen/scripts" \
  -type f \( -name '*.sh' -o -name '*.py' -o -name web-search \) -exec chmod +x {} +

mkdir -p "$HOME/.local/bin" "$HOME/Pictures/wallpapers" "$HOME/.config/cava" \
         "$HOME/.config/btop/themes" "$HOME/.config/swayosd"
[[ -e "$HOME/.local/bin/wallpaper-sync" ]] ||
  ln -sfn "$conf/quickshell/scripts/wallpaper-sync.sh" "$HOME/.local/bin/wallpaper-sync"

# Files gathered by collect.sh. Existing files are left alone.
x="$repo/extras"
for f in "$x"/wallpapers/*; do
  [[ -f "$f" && ! -e "$HOME/Pictures/wallpapers/$(basename "$f")" ]] && cp "$f" "$HOME/Pictures/wallpapers/"
done
for f in "$x"/local-bin/*; do
  dest="$HOME/.local/bin/$(basename "$f")"
  [[ -f "$f" && ! -e "$dest" ]] || continue
  cp "$f" "$dest"; chmod u+wx "$dest"
  # NixOS has no /bin/bash or /usr/bin/python3
  sed -i -E '1s@^#! */(usr/)?bin/(bash|python3?|fish)@#!/usr/bin/env \2@' "$dest"
done
[[ -f "$x/starship.toml" && ! -e "$conf/starship.toml" ]] && cp "$x/starship.toml" "$conf/"
if [[ -f "$x/spicetify-refresh.sh" ]]; then
  cp "$x/spicetify-refresh.sh" "$conf/matugen/scripts/"
  chmod u+wx "$conf/matugen/scripts/spicetify-refresh.sh"
fi

[[ -d "$backup" ]] && echo "Old files are in $backup"
echo "Next: put wallpapers in ~/Pictures/wallpapers, log in to Hyprland, press SUPER+W."
