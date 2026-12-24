#!/usr/bin/env python3
"""Is this computer a laptop or a desktop, and what is its battery doing?

Prints one JSON line:  {"laptop": true, "battery": 74, "charging": false}
A desktop always reports battery -1 and charging false.

  chassis.py          print once
  chassis.py --watch  print every 3 s (used by the battery widget)

A machine is a laptop if its firmware says it is portable, or if it has a system
battery (BAT*). Mouse / headset batteries (scope "Device") do not count.
"""
import glob
import json
import os
import sys
import time

SYS = os.environ.get("CHASSIS_SYS", "/sys")     # overridable for testing
# SMBIOS chassis types: portable, laptop, notebook, sub-notebook, tablet, convertible, detachable
PORTABLE = {"8", "9", "10", "14", "30", "31", "32"}


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def state():
    batteries = [b for b in sorted(glob.glob(SYS + "/class/power_supply/BAT*"))
                 if read(b + "/scope") != "Device"]
    laptop = bool(batteries) or read(SYS + "/class/dmi/id/chassis_type") in PORTABLE
    level, charging = -1, False
    if laptop:
        levels = []
        for b in batteries:
            value = read(b + "/capacity")
            if value.isdigit():
                levels.append(min(100, int(value)))
                charging = charging or read(b + "/status") == "Charging"
        if levels:
            level = round(sum(levels) / len(levels))
    return {"laptop": laptop, "battery": level, "charging": charging}


if __name__ == "__main__":
    try:
        while True:
            print(json.dumps(state()), flush=True)
            if "--watch" not in sys.argv:
                break
            time.sleep(3)
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
