#!/usr/bin/env python3
"""NetworkManager / BlueZ backend for ConnectionPanel.qml.

Commands:
  wifi-list
  bluetooth-list
  wifi-connect <BSSID>     (password is read from stdin; empty = try saved/open)
  connect <MAC>
  disconnect <MAC>
  pair <MAC>
"""
from __future__ import annotations
import json
import os
import subprocess
import sys
import tempfile


def run(args, *, timeout=20, input_text=None):
    return subprocess.run(args, text=True, input=input_text, capture_output=True,
                          timeout=timeout, check=False)


def emit(value):
    print(json.dumps(value, ensure_ascii=False))


def wifi_list():
    cmd = ["nmcli", "-t", "--escape", "yes", "-f",
           "IN-USE,SSID,BSSID,SIGNAL,SECURITY", "dev", "wifi", "list"]
    p = run(cmd + ["--rescan", "yes"], timeout=25)
    if p.returncode:  # e.g. "scanning not allowed immediately", fall back to cached list
        p = run(cmd + ["--rescan", "no"], timeout=10)
    if p.returncode:
        raise RuntimeError(p.stderr.strip() or "Could not scan Wi-Fi networks")
    rows = []
    for line in p.stdout.splitlines():
        fields, part, escaped = [], "", False
        for ch in line:
            if escaped:
                part += ch
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == ":":
                fields.append(part); part = ""
            else:
                part += ch
        fields.append(part)
        if len(fields) < 5:
            continue
        active, ssid, bssid, signal, security = fields[:5]
        if not ssid:
            ssid = "Hidden network"
        try:
            strength = max(0, min(100, int(signal)))
        except ValueError:
            strength = 0
        rows.append({"name": ssid, "id": bssid, "signal": strength,
                     "secure": bool(security and security != "--"),
                     "connected": active == "*", "kind": "wifi"})
    rows.sort(key=lambda x: (not x["connected"], -x["signal"], x["name"].lower()))
    emit({"ok": True, "items": rows})


def bluetooth_list():
    run(["bluetoothctl", "power", "on"], timeout=8)
    try:
        run(["bluetoothctl", "--timeout", "4", "scan", "on"], timeout=8)
    except subprocess.TimeoutExpired:
        pass
    p = run(["bluetoothctl", "devices"], timeout=8)
    if p.returncode:
        raise RuntimeError(p.stderr.strip() or "Could not scan Bluetooth devices")
    info = run(["bluetoothctl", "devices", "Connected"], timeout=8)
    connected = set()
    for line in info.stdout.splitlines():
        bits = line.split()
        if len(bits) >= 2:
            connected.add(bits[1].upper())
    rows = []
    for line in p.stdout.splitlines():
        bits = line.split(maxsplit=2)
        if len(bits) >= 3:
            mac = bits[1]
            rows.append({"name": bits[2], "id": mac, "signal": 68,
                         "secure": True, "connected": mac.upper() in connected,
                         "kind": "bluetooth"})
    rows.sort(key=lambda x: (not x["connected"], x["name"].lower()))
    emit({"ok": True, "items": rows})


def wifi_connect(bssid):
    password = sys.stdin.readline().rstrip("\r\n")

    # No password given: try open / already-saved networks without one.
    if not password:
        p = run(["nmcli", "--wait", "25", "dev", "wifi", "connect", bssid], timeout=32)
        if p.returncode:
            raise RuntimeError(p.stderr.strip() or "Wi-Fi connection failed")
        emit({"ok": True, "message": "Connected"})
        return

    # nmcli's password file avoids placing the password in the process arguments.
    fd, path = tempfile.mkstemp(prefix="qs-wifi-", text=True)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write("802-11-wireless-security.psk:" + password.replace("\\", "\\\\").replace("\n", "") + "\n")
        p = run(["nmcli", "--wait", "25", "--passwd-file", path,
                 "dev", "wifi", "connect", bssid], timeout=32)
        if p.returncode:
            raise RuntimeError(p.stderr.strip() or "Wi-Fi connection failed")
        emit({"ok": True, "message": "Connected"})
    finally:
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass


def bluetooth_action(action, mac):
    if action == "connect":
        # Pairing first is harmless for already-paired devices and enables
        # devices that require an explicit pairing step.
        info = run(["bluetoothctl", "info", mac], timeout=8)
        pair = info
        if "Paired: yes" not in info.stdout:
            try:
                pair = run(["bluetoothctl", "pair", mac], timeout=25)
            except subprocess.TimeoutExpired:
                pass
        connect = run(["bluetoothctl", "connect", mac], timeout=25)
        if connect.returncode:
            detail = connect.stderr.strip() or pair.stderr.strip() or "Bluetooth connection failed"
            raise RuntimeError(detail)
        emit({"ok": True, "message": connect.stdout.strip() or "Connected"})
        return
    p = run(["bluetoothctl", action, mac], timeout=25)
    if p.returncode:
        raise RuntimeError(p.stderr.strip() or f"Bluetooth {action} failed")
    emit({"ok": True, "message": p.stdout.strip() or "Done"})


def main():
    if len(sys.argv) < 2:
        raise RuntimeError("Missing command")
    cmd = sys.argv[1]
    if cmd == "wifi-list": wifi_list()
    elif cmd == "bluetooth-list": bluetooth_list()
    elif cmd == "wifi-connect" and len(sys.argv) == 3: wifi_connect(sys.argv[2])
    elif cmd in ("connect", "disconnect", "pair") and len(sys.argv) == 3:
        bluetooth_action(cmd, sys.argv[2])
    else:
        raise RuntimeError("Unknown command or missing device ID")


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError as exc:
        emit({"ok": False, "error": f"{exc.filename or 'required tool'} is not installed"})
        sys.exit(1)
    except subprocess.TimeoutExpired:
        emit({"ok": False, "error": "Timed out"})
        sys.exit(1)
    except Exception as exc:
        emit({"ok": False, "error": str(exc)})
        sys.exit(1)
