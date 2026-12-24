#!/usr/bin/env bash

export LC_ALL=C.UTF-8

WIDTH=36
GAP="   •   "

status=$(playerctl status 2>/dev/null)
song=$(playerctl metadata --format '{{ title }} — {{ artist }}' 2>/dev/null)

if [[ "$status" != "Playing" || -z "$song" ]]; then
    echo "♫ Nothing playing"
    exit 0
fi

text="${song}${GAP}"
length=${#text}

# Repeat for seamless scrolling
text="${text}${text}"

# One character every 500 ms
offset=$(( ($(date +%s%N) / 500000000) % length ))

visible="${text:offset:WIDTH}"

printf "%-${WIDTH}s" "$visible"
