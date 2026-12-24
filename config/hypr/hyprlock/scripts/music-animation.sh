#!/usr/bin/env bash

animation_frames=("▂▄▆" "▄▂▆" "▄▆▂" "▆▄▂" "▆▂▄")

frame=$(( ($(date +%s%N) / 300000000) % ${#animation_frames[@]} ))

status=$(playerctl status 2>/dev/null)

case "$status" in
    Playing)
        echo "${animation_frames[$frame]}"
        ;;
    Paused)
        echo ""
        ;;
    *)
        echo ""
        ;;
esac
