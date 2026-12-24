#!/usr/bin/env python3
"""OBS Studio status for the Irodori bar.

Detects whether OBS is running and, when the WebSocket plugin is available and
configured, reports recording / streaming / virtual-camera activity.

Secrets (optional):
  secrets.json  →  "obsPassword": "..."
  or env OBS_WEBSOCKET_PASSWORD

No password is ever printed. If the WebSocket is unreachable the script falls
back to a process-only check so the bar still shows "OBS running" vs idle.
"""

import json
import os
import sys
import subprocess

HOST = os.environ.get("OBS_WEBSOCKET_HOST", "localhost")
PORT = int(os.environ.get("OBS_WEBSOCKET_PORT", "4455"))
TIMEOUT = 1.5

def load_password():
    # Prefer environment, then secrets.json next to this script's shell root.
    pw = os.environ.get("OBS_WEBSOCKET_PASSWORD", "")
    if pw:
        return pw
    # secrets.json lives in the quickshell root (two levels up from scripts/)
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    secrets = os.path.join(root, "secrets.json")
    try:
        with open(secrets, "r", encoding="utf-8") as f:
            data = json.load(f)
        return data.get("obsPassword") or data.get("obs_websocket_password") or ""
    except Exception:
        return ""

def obs_process_running():
    """True if an OBS Studio process is alive (not just any binary named obs)."""
    try:
        out = subprocess.check_output(
            ["pgrep", r"^\.?obs(-w[a-z]*)?$"], stderr=subprocess.DEVNULL, text=True
        )
        return bool(out.strip())
    except Exception:
        try:
            # Some installs use obs-studio binary name
            out = subprocess.check_output(
                ["pgrep", "-f", r"(^|/)obs( |$)"], stderr=subprocess.DEVNULL, text=True
            )
            return bool(out.strip())
        except Exception:
            return False

def via_websocket(password):
    """Return a status dict using obsws_python, or None on any failure."""
    try:
        import obsws_python as obs
    except ImportError:
        return None
    try:
        client = obs.ReqClient(host=HOST, port=PORT, password=password or "", timeout=TIMEOUT)
        recording = False
        paused = False
        streaming = False
        vcam = False
        try:
            rs = client.get_record_status()
            recording = bool(getattr(rs, "output_active", False))
            paused = bool(getattr(rs, "output_paused", False))
        except Exception:
            pass
        try:
            ss = client.get_stream_status()
            streaming = bool(getattr(ss, "output_active", False))
        except Exception:
            pass
        try:
            # Virtual camera (OBS 28+)
            vs = client.get_virtual_cam_status()
            vcam = bool(getattr(vs, "output_active", False))
        except Exception:
            pass

        if len(sys.argv) > 1 and sys.argv[1] == "toggle":
            try:
                client.toggle_record_pause()
            except Exception:
                pass

        parts = []
        if recording and not paused:
            parts.append("rec")
        elif paused:
            parts.append("pause")
        if streaming:
            parts.append("live")
        if vcam:
            parts.append("vcam")

        if not parts:
            return {
                "text": "OBS",
                "icon": "󰕧",
                "state": "idle",
                "tooltip": "OBS running · idle",
                "class": "idle",
            }
        # Combined states
        if "rec" in parts and "live" in parts:
            text, icon, state, tip = "REC+LIVE", "󰕧", "both", "Recording & streaming"
        elif "rec" in parts:
            text, icon, state, tip = "REC", "󰻃", "recording", "Recording"
        elif "pause" in parts:
            text, icon, state, tip = "PAUSE", "󰏤", "paused", "Recording paused"
        elif "live" in parts:
            text, icon, state, tip = "LIVE", "󰐻", "streaming", "Streaming"
        else:
            text, icon, state, tip = "VCAM", "󰄀", "vcam", "Virtual camera active"
        return {
            "text": text,
            "icon": icon,
            "state": state,
            "tooltip": "OBS: " + tip,
            "class": state,
        }
    except Exception:
        return None

def main():
    running = obs_process_running()
    if not running:
        print(json.dumps({
            "text": "",
            "icon": "",
            "state": "off",
            "tooltip": "OBS not running",
            "class": "off",
        }))
        return

    password = load_password()
    status = via_websocket(password)
    if status is not None:
        print(json.dumps(status))
        return

    # Fallback: process is up but WebSocket unavailable / not configured
    print(json.dumps({
        "text": "OBS",
        "icon": "󰕧",
        "state": "running",
        "tooltip": "OBS running (WebSocket unavailable — enable obs-websocket & set obsPassword in secrets.json)",
        "class": "running",
        "fallback": True,
    }))

if __name__ == "__main__":
    main()
