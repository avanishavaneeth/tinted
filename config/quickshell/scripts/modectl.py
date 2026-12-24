#!/usr/bin/env python3
"""modectl.py -- the three desktop modes for Irodori / OpenCloud.

Modes are temporary overrides, not saved settings. Saved files (bar.json, theme.json,
settings.json, look.lua, settings.lua, preferences.json) are never written by this script.

  default   everyday desktop: translucent UI, bar, widgets, Rofi, notifications.
            (internal name "active"; also accepted: normal, none, clear, restore)
  dnd       Do Not Disturb (was "zen", still accepted): nothing disturbs you: solid surfaces only (no blur or transparency), disc and
            fluid shapes, the compact island bar, Do Not Disturb, quiet motion.
  focus     compact bar with ONLY the time (no notifications, media, weather), no desktop widgets,
            no Rofi, fast animations (2.5x). The Focus launcher is the way in. Windows edge to edge.

The previous compositor values are snapshotted the first time a mode is entered and pushed
back with `hyprctl keyword` when the mode is cleared. Shell-side overrides are published in
mode-state.json, which Preferences.qml watches (uiMode decides the look).

Focus also stops background programs that would pull you out of it: `rofi` always, plus any
program names listed (one per line, # for comments) in focus-stop.txt next to this project's
mode-state.json. They are stopped with `pkill -x`, nothing is ever restarted or uninstalled.

Paths are derived from this script's location, so testing a copy in Downloads
does not touch an installed shell. Overrides:

  IRODORI_MODE_FILE   alternate mode-state.json (for isolated tests)
  IRODORI_NO_HYPR=1   skip all hyprctl calls (static testing)
  IRODORI_NO_KILL=1   skip stopping programs when entering focus (static testing)

Usage:
  modectl.py status
  modectl.py set default|dnd|focus
  modectl.py cycle
  modectl.py clear
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
SHELL_DIR = SCRIPT_DIR.parent

VALID_MODES = ("dnd", "focus", "active")
ORDER = ("active", "dnd", "focus")

# Compositor keys any mode may touch; the snapshot/restore covers exactly these.
COMMON_HYPR = {
    "decoration:blur:enabled": False,
    "decoration:shadow:enabled": False,
    "general:border_size": 0,
}

PROFILES: dict[str, dict[str, Any]] = {
    "dnd": {
        "label": "Do Not Disturb — solid, quiet, nothing disturbs",
        "overrides": {
            "uiMode": "dnd",
            "dnd": True,
            "hideDistractions": True,
            "animationScale": 0.85,   # calm (multiplier: higher = faster)
        },
        "hypr": dict(COMMON_HYPR, **{
            "general:gaps_in": 8,
            "general:gaps_out": 16,
            "decoration:rounding": 22,
        }),
        "stop": [],
    },
    "focus": {
        "label": "Focus — fast, compact bar shows only the time, no Rofi",
        "overrides": {
            "uiMode": "focus",
            "dnd": True,
            "hideDistractions": True,
            "animationScale": 2.5,    # fast and snappy
        },
        "hypr": dict(COMMON_HYPR, **{
            "general:gaps_in": 0,
            "general:gaps_out": 0,
            "decoration:rounding": 0,
        }),
        "stop": ["rofi"],
    },
    "active": {
        "label": "Default — everyday desktop",
        "overrides": {},
        "hypr": {},
        "stop": [],
    },
}

# Only these keys are ever pushed to the compositor. Values are runtime-only.
HYPR_OPTIONS = tuple(dict.fromkeys(k for p in PROFILES.values() for k in p["hypr"]))


def mode_path() -> Path:
    override = os.environ.get("IRODORI_MODE_FILE")
    return Path(override).expanduser() if override else SHELL_DIR / "mode-state.json"


def no_hypr() -> bool:
    return os.environ.get("IRODORI_NO_HYPR", "").strip().lower() in ("1", "true", "yes")


def fail(message: str) -> None:
    print("modectl: " + message, file=sys.stderr)
    raise SystemExit(1)


def read_state(path: Path) -> dict[str, Any]:
    try:
        raw = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return {"mode": "active", "overrides": {}, "snapshot": {}}
    except OSError as exc:
        fail("cannot read {}: {}".format(path, exc))
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        fail("{} is not valid JSON ({}); use 'clear --force' to discard it".format(path, exc.msg))
    if not isinstance(data, dict):
        fail("{} must contain a JSON object".format(path))
    data.setdefault("mode", "active")
    data.setdefault("overrides", {})
    data.setdefault("snapshot", {})
    return data


def write_state(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".mode-", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2, sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    except OSError as exc:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        fail("cannot write {}: {}".format(path, exc))


def hyprctl(args: list[str]) -> str | None:
    """Return stdout on success, None when unavailable. Never raises."""
    if no_hypr():
        return None
    try:
        result = subprocess.run(
            ["hyprctl", *args],
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    return result.stdout.strip() if result.returncode == 0 else None


def snapshot_hypr() -> dict[str, Any]:
    snap: dict[str, Any] = {}
    for option in HYPR_OPTIONS:
        out = hyprctl(["getoption", option, "-j"])
        if not out:
            continue
        try:
            data = json.loads(out)
        except json.JSONDecodeError:
            continue
        if isinstance(data, dict) and "value" in data:
            snap[option] = data["value"]
    return snap


def apply_hypr(values: dict[str, Any]) -> list[str]:
    failed: list[str] = []
    for option, value in values.items():
        text = "true" if value is True else ("false" if value is False else str(value))
        if hyprctl(["keyword", option, text]) is None and not no_hypr():
            failed.append(option)
    return failed


def normalise(name: str) -> str:
    key = name.strip().lower()
    if key in ("normal", "none", "clear", "restore", "active", "default"):
        return "active"
    if key in ("zen", "donotdisturb", "do-not-disturb", "do_not_disturb"):
        return "dnd"   # the old name keeps working in keybinds and scripts
    if key not in VALID_MODES:
        fail("unknown mode {!r}; choose from {}".format(name, ", ".join(VALID_MODES)))
    return key


def stop_list(name: str) -> list[str]:
    names = list(PROFILES[name].get("stop", []))
    if name == "focus":
        extra = mode_path().parent / "focus-stop.txt"
        try:
            for line in extra.read_text(encoding="utf-8").splitlines():
                line = line.split("#", 1)[0].strip()
                if line and line not in names and all(c.isalnum() or c in "-_." for c in line):
                    names.append(line)
        except OSError:
            pass
    return names


def stop_programs(names: list[str]) -> list[str]:
    """pkill -x each name. Returns the ones that were running and got stopped."""
    stopped: list[str] = []
    if os.environ.get("IRODORI_NO_KILL", "").strip().lower() in ("1", "true", "yes"):
        return stopped
    for name in names:
        try:
            r = subprocess.run(["pkill", r"^\.?" + name.replace(".", r"\.") + r"(-w[a-z]*)?$"], capture_output=True, timeout=3, check=False)
        except (OSError, subprocess.SubprocessError):
            continue
        if r.returncode == 0:
            stopped.append(name)
    return stopped


def cmd_status(path: Path) -> int:
    state = read_state(path)
    print(json.dumps({
        "mode": state.get("mode", "active"),
        "overrides": state.get("overrides", {}),
        "has_snapshot": bool(state.get("snapshot")),
        "state_file": str(path),
        "active": state.get("mode", "active") != "active",
    }, sort_keys=True))
    return 0


def cmd_set(path: Path, requested: str, force: bool = False) -> int:
    name = normalise(requested)
    state = read_state(path)

    if not force and state.get("snapshot") and state.get("mode", "active") != "active":
        # Moving directly from one mode to another: restore first so the next
        # snapshot describes the user's real preferences, not the old override.
        apply_hypr(state["snapshot"])

    if name == "active":
        if state.get("snapshot"):
            failed = apply_hypr(state["snapshot"])
            if failed:
                print("modectl: could not restore " + ", ".join(failed), file=sys.stderr)
        try:
            path.unlink()
        except FileNotFoundError:
            pass
        except OSError as exc:
            fail("cannot remove {}: {}".format(path, exc))
        print("Default — saved preferences restored")
        return 0

    profile = PROFILES[name]
    snapshot = state.get("snapshot") if state.get("mode") == name else snapshot_hypr()
    if not snapshot and not no_hypr():
        print("modectl: no compositor snapshot; only shell overrides will be restored",
              file=sys.stderr)

    failed = apply_hypr(profile["hypr"])
    stopped = stop_programs(stop_list(name))
    write_state(path, {
        "mode": name,
        "overrides": dict(profile["overrides"]),
        "snapshot": snapshot,
    })
    print(profile["label"] + (" (some compositor keys failed)" if failed else ""))
    if stopped:
        print("modectl: stopped " + ", ".join(stopped), file=sys.stderr)
    if failed:
        print("modectl: failed keys: " + ", ".join(failed), file=sys.stderr)
    return 0


def cmd_cycle(path: Path) -> int:
    state = read_state(path)
    current = state.get("mode", "active")
    try:
        idx = ORDER.index(current)
    except ValueError:
        idx = 0
    return cmd_set(path, ORDER[(idx + 1) % len(ORDER)])


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("status", help="print the active mode and overrides as JSON")
    set_cmd = sub.add_parser("set", help="activate a mode")
    set_cmd.add_argument("name")
    set_cmd.add_argument("--force", action="store_true", help="do not restore the previous mode first")
    sub.add_parser("cycle", help="move to the next mode")
    clear_cmd = sub.add_parser("clear", help="restore saved preferences")
    clear_cmd.add_argument("--force", action="store_true")
    sub.add_parser("current", help="print the active mode name")

    args = parser.parse_args(argv)
    path = mode_path()

    if args.command == "status":
        return cmd_status(path)
    if args.command == "current":
        print(read_state(path).get("mode", "active"))
        return 0
    if args.command == "set":
        return cmd_set(path, args.name, args.force)
    if args.command == "cycle":
        return cmd_cycle(path)
    return cmd_set(path, "active", args.force)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        fail("interrupted")
