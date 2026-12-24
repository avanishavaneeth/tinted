#!/usr/bin/env bash
pkill -u "$USER" '^\.?swayosd-server(-w[a-z]*)?$' 2>/dev/null || true
sleep 0.2
server=$(command -v swayosd-server || echo /usr/sbin/swayosd-server)
nohup "$server" >"${XDG_RUNTIME_DIR:-/tmp}/swayosd-server.log" 2>&1 </dev/null &
