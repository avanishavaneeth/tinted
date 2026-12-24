#!/usr/bin/env bash
# Run once after the rebuild and ./install.sh, as your normal user.
set -euo pipefail
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user -y flathub com.spotify.Client

prefs="$HOME/.var/app/com.spotify.Client/config/spotify/prefs"
if [[ ! -f "$prefs" ]]; then
  echo "Open Spotify, log in, wait a minute, close it, then run this script again."
  exit 0
fi
app="$(flatpak info --user --show-location com.spotify.Client)/files/extra/share/spotify"
[[ -f "$HOME/.config/spicetify/Themes/Matugen/color.ini" ]] ||
  { echo "Pick a wallpaper first (SUPER+W), then run this again."; exit 1; }
spicetify config spotify_path "$app" prefs_path "$prefs" \
  current_theme Matugen color_scheme matugen inject_css 1 replace_colors 1
spicetify backup apply
