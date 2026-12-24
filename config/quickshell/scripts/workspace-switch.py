#!/usr/bin/env python3
"""Switch Hyprland workspace. Used by ClockDrawer workspaces tab.

Usage:
    python3 workspace-switch.py <id>
    python3 workspace-switch.py 3
"""
from __future__ import annotations

import os
import shutil
import socket
import subprocess
import sys


def dispatch_via_socket(target: str) -> bool:
    """Send the dispatch straight to Hyprland (no hyprctl process). True on success."""
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not sig or not runtime:
        return False
    path = os.path.join(runtime, "hypr", sig, ".socket.sock")
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(2.0)
            sock.connect(path)
            sock.sendall(("dispatch workspace " + target).encode())
            reply = b""
            while True:
                chunk = sock.recv(4096)
                if not chunk:
                    break
                reply += chunk
        return reply.strip() == b"ok"
    except OSError:
        return False


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: workspace-switch.py <workspace-id>", file=sys.stderr)
        return 2

    target = sys.argv[1].strip()
    if not target:
        print("empty workspace id", file=sys.stderr)
        return 2

    if dispatch_via_socket(target):
        return 0

    hyprctl = shutil.which("hyprctl")
    if not hyprctl:
        print("hyprctl not found on PATH", file=sys.stderr)
        return 127

    # Prefer numeric / named workspace dispatch. Same as: hyprctl dispatch workspace N
    cmd = [hyprctl, "dispatch", "workspace", target]
    try:
        proc = subprocess.run(
            cmd,
            check=False,
            capture_output=True,
            text=True,
        )
    except OSError as exc:
        print(f"failed to run hyprctl: {exc}", file=sys.stderr)
        return 1

    if proc.returncode != 0:
        err = (proc.stderr or proc.stdout or "").strip()
        print(err or f"hyprctl exited {proc.returncode}", file=sys.stderr)
        return proc.returncode or 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
