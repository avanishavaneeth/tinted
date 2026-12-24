#!/usr/bin/env bash
# Sync Daylight SDDM wallpaper/palette from the current desktop state.
# Does NOT restart SDDM. Safe to run on wallpaper changes.
# Usage: sync-sddm-theme.sh [--wallpaper PATH] [--scheme light|dark]

set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/wallpaper-sync.sh" "$@"
