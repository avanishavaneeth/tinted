#!/usr/bin/env bash
# Run after a wallpaper change: copy the new Matugen colours into Spotify.
command -v spicetify >/dev/null || exit 0
spicetify refresh
