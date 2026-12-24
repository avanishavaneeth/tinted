#!/usr/bin/env python3
"""KDE Connect bridge for panels/KdeConnectPanel.qml. Prints one JSON object."""
import json, subprocess, sys

SVC, BASE = "org.kde.kdeconnect", "/modules/kdeconnect"
DEV = SVC + ".device"

def run(*cmd, timeout=20):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if r.returncode:
        raise RuntimeError((r.stderr or r.stdout).strip() or cmd[0] + " failed")
    return r.stdout.strip()

def bus(*args):
    out = run("busctl", "--user", "--json=short", *args)
    return json.loads(out)["data"] if out else None

def prop(path, iface, name, default):
    try:
        return bus("get-property", SVC, path, iface, name)
    except (RuntimeError, ValueError):
        return default          # plugin off, or an older KDE Connect

def devices():
    ids = bus("call", SVC, BASE, SVC + ".daemon", "devices", "bb", "false", "false")[0]
    out = []
    for i in ids:
        p = f"{BASE}/devices/{i}"
        out.append({
            "id": i,
            "name": prop(p, DEV, "name", i),
            "type": prop(p, DEV, "type", "phone"),
            "reachable": prop(p, DEV, "isReachable", False),
            "paired": prop(p, DEV, "isPaired", False),
            "incoming": prop(p, DEV, "isPairRequestedByPeer", False),
            "battery": prop(p + "/battery", DEV + ".battery", "charge", -1),
            "charging": prop(p + "/battery", DEV + ".battery", "isCharging", False),
        })
    out.sort(key=lambda d: (not d["reachable"], not d["paired"], d["name"].lower()))
    return out

def cli(dev, *args):
    run("kdeconnect-cli", "-d", dev, *args, timeout=45)

def act(cmd, args):
    if cmd == "list":
        return {"devices": devices()}
    if cmd == "refresh":
        run("kdeconnect-cli", "--refresh")
        return {}
    dev = args[0]
    simple = {"ping": "--ping", "ring": "--ring", "clipboard": "--send-clipboard",
              "pair": "--pair", "unpair": "--unpair"}
    if cmd in simple:
        cli(dev, simple[cmd])
    elif cmd in ("accept", "reject"):
        bus("call", SVC, f"{BASE}/devices/{dev}", DEV,
            "acceptPairing" if cmd == "accept" else "cancelPairing")
    elif cmd == "send":                      # text field: links open on the phone
        text = args[1]
        cli(dev, "--share" if text.startswith(("http://", "https://")) else "--share-text", text)
    elif cmd == "file":
        r = subprocess.run(["zenity", "--file-selection", "--multiple", "--separator=\n"],
                           capture_output=True, text=True)
        if r.returncode:
            return {}                        # picker cancelled
        for f in r.stdout.splitlines():
            cli(dev, "--share", f)
    elif cmd == "browse":
        cli(dev, "--mount")
        path = run("kdeconnect-cli", "-d", dev, "--get-mount-point")
        subprocess.Popen(["xdg-open", path], start_new_session=True)
    else:
        raise RuntimeError("unknown command: " + cmd)
    done = {"ping": "Ping sent", "ring": "Ringing", "clipboard": "Clipboard sent", "send": "Sent",
            "file": "File sent", "pair": "Accept the request on your phone"}
    return {"message": done.get(cmd, "")}

if __name__ == "__main__":
    try:
        print(json.dumps({"ok": True, **act(sys.argv[1], sys.argv[2:])}))
    except FileNotFoundError as e:
        print(json.dumps({"ok": False, "error": f"{e.filename} is not installed"}))
    except Exception as e:
        print(json.dumps({"ok": False, "error": str(e).splitlines()[0] if str(e) else "failed"}))
