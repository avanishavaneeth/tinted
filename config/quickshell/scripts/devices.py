#!/usr/bin/env python3
"""Prints one JSON line every ~3 s listing connected Bluetooth devices and wired audio
devices (headphones / headset jacks and USB audio) for ClockDrawer's Profile tab.

Needs: bluetoothctl (BlueZ) for Bluetooth, pactl (PipeWire-pulse or PulseAudio) for wired.
Either one missing just means that kind of device is not listed.
"""
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

ENV = dict(os.environ, LC_ALL="C")


def run(cmd, timeout=2.5):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=ENV)
        return r.returncode, r.stdout
    except Exception:
        return 1, ""


# ---------------------------------------------------------------- Bluetooth
def bt_info(mac):
    _, out = run(["bluetoothctl", "info", mac])
    info = {"name": "", "icon": "", "battery": -1, "connected": False}
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("Alias:"):
            info["name"] = line[6:].strip()
        elif line.startswith("Name:") and not info["name"]:
            info["name"] = line[5:].strip()
        elif line.startswith("Icon:"):
            info["icon"] = line[5:].strip()
        elif line.startswith("Connected:"):
            info["connected"] = "yes" in line
        elif line.startswith("Battery Percentage:"):
            m = re.search(r"\((\d+)\)", line)
            if m:
                info["battery"] = int(m.group(1))
    return info


def bluetooth_devices():
    macs = []
    code, out = run(["bluetoothctl", "devices", "Connected"])
    if code == 0:
        for line in out.splitlines():
            m = re.match(r"Device\s+([0-9A-Fa-f:]{17})", line.strip())
            if m:
                macs.append(m.group(1))
    else:
        # Older BlueZ has no "devices Connected": check every paired device instead.
        _, out = run(["bluetoothctl", "devices"])
        for line in out.splitlines():
            m = re.match(r"Device\s+([0-9A-Fa-f:]{17})", line.strip())
            if m:
                macs.append(m.group(1))

    devices = []
    for mac in macs:
        info = bt_info(mac)
        if not info["connected"]:
            continue
        devices.append({
            "key": "bluetooth:" + mac,
            "kind": "bluetooth",
            "name": info["name"] or mac,
            "icon": info["icon"] or "bluetooth",
            "battery": info["battery"],
        })
    return devices


# -------------------------------------------------------------------- Wired
PORT_RE = re.compile(
    r"^[ \t]+([^\s:]+):[ \t]*(.+?)[ \t]*\(type:[ \t]*([^,)]+),[^\n]*?(not available|availability unknown|available)\)[ \t]*$",
    re.M,
)


def sinks_from_text(out):
    sinks = []
    for block in re.split(r"^Sink #\d+", out, flags=re.M)[1:]:
        name = re.search(r"^\s*Name:\s*(.+)$", block, re.M)
        desc = re.search(r"^\s*Description:\s*(.+)$", block, re.M)
        ports = [
            {"name": m.group(1), "description": m.group(2), "type": m.group(3), "availability": m.group(4)}
            for m in PORT_RE.finditer(block)
        ]
        sinks.append({
            "name": name.group(1).strip() if name else "",
            "description": desc.group(1).strip() if desc else "",
            "ports": ports,
        })
    return sinks


def list_sinks():
    code, out = run(["pactl", "--format=json", "list", "sinks"])
    if code == 0 and out.strip():
        try:
            data = json.loads(out)
            if isinstance(data, list):
                return data
        except ValueError:
            pass
    code, out = run(["pactl", "list", "sinks"])
    return sinks_from_text(out) if code == 0 else []


def wired_devices():
    devices = []
    seen = set()

    def add(key, name, icon):
        if key not in seen:
            seen.add(key)
            devices.append({"key": key, "kind": "wired", "name": name, "icon": icon, "battery": -1})

    for sink in list_sinks():
        sink_name = str(sink.get("name") or "")
        if sink_name.startswith("bluez"):
            continue  # Bluetooth sinks are listed through BlueZ instead

        for port in sink.get("ports") or []:
            if port.get("availability") != "available":
                continue
            text = (str(port.get("type") or "") + " " + str(port.get("name") or "")).lower()
            if "headphone" in text:
                add("wired:headphones", "Headphones", "headphones")
            elif "headset" in text:
                add("wired:headset", "Headset", "headset")

        if sink_name.startswith("alsa_output.usb"):
            desc = str(sink.get("description") or "USB audio")
            add("wired:" + sink_name, desc, "audio-card")

    return devices


def main():
    with ThreadPoolExecutor(max_workers=2) as pool:
        while True:
            # The two probes are independent subprocess waits: run them side by side.
            bt = pool.submit(bluetooth_devices)
            wired = pool.submit(wired_devices)
            print(json.dumps({"devices": bt.result() + wired.result()}), flush=True)
            time.sleep(3)


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
