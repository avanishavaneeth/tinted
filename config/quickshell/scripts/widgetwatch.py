#!/usr/bin/env python3
"""For widget auto-hide: stream the pointer position and which monitors have windows open."""
import json, subprocess, sys, time

def hypr(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=2).stdout

def busy_monitors(monitors, workspaces):
    count = {w["id"]: w.get("windows", 0) for w in workspaces}
    out = []
    for m in monitors:
        ids = [m.get("activeWorkspace", {}).get("id"), m.get("specialWorkspace", {}).get("id")]
        if any(i and count.get(i, 0) > 0 for i in ids):
            out.append(m["name"])
    return out

def main():
    busy, tick = [], 0
    while True:
        try:
            if tick % 3 == 0:       # windows change far less often than the pointer moves
                busy = busy_monitors(json.loads(hypr("-j", "monitors")), json.loads(hypr("-j", "workspaces")))
            x, y = (int(float(v)) for v in hypr("cursorpos").split(","))
            print(json.dumps({"x": x, "y": y, "busy": busy}), flush=True)
        except (ValueError, KeyError, subprocess.TimeoutExpired):
            pass
        tick += 1
        time.sleep(0.15)

if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt, FileNotFoundError):
        sys.exit(0)
