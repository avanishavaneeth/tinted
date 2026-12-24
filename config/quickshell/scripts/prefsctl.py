#!/usr/bin/env python3
"""prefsctl.py -- small, atomic writer for the shell-wide preferences file.

This is the only writer of preferences.json. QML reads the file with FileView and
updates its in-memory value optimistically; this script makes the change durable.

Nothing here touches Hyprland, the live session, or ~/.config directly: paths are
derived from this script's location, so a copy of the project in Downloads can be
tested without affecting an installed shell. IRODORI_PREFS_FILE may be set to
override the target file for isolated tests.

Usage:
    prefsctl.py get [key]
    prefsctl.py set <key> <value>
    prefsctl.py reset [key]
    prefsctl.py status

Exit status is 0 on success, 1 on a bad key/value or I/O error. Errors are printed
as "prefsctl: ..." on stderr so the QML side can show them.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
SHELL_DIR = SCRIPT_DIR.parent

DEFAULTS: dict[str, Any] = {
    "version": 1,
    "clock24h": False,
    "panelOpacity": 82,
    "reducedMotion": False,
    "notifyDnd": False,     # silence notification popups (notification centre bell)
    "borders": False,
    "weatherEnabled": True,
    "weatherUnit": "c",
    "weatherProvider": "open-meteo",
    "weatherLat": 9.93,   # preset: Kochi (0 + 0 = locate from IP)
    "weatherLon": 76.27,
}

# Accepted types and limits. Unknown keys are rejected instead of silently
# accumulating dead settings in the file.
BOOL_KEYS = ("clock24h", "reducedMotion", "notifyDnd", "borders", "weatherEnabled")
INT_KEYS = ("version", "panelOpacity")
# Text preferences with a fixed set of allowed values.
CHOICE_KEYS = {"weatherUnit": ("c", "f"),
                "weatherProvider": ("open-meteo", "openweathermap", "weatherapi")}
# Decimal degrees; 0 and 0 means "work it out from the IP address".
FLOAT_KEYS = {"weatherLat": (-90.0, 90.0), "weatherLon": (-180.0, 180.0)}


def prefs_path() -> Path:
    override = os.environ.get("IRODORI_PREFS_FILE")
    return Path(override).expanduser() if override else SHELL_DIR / "preferences.json"


# Secrets (API keys) live in their own file, never in preferences.json: preferences.json is
# meant to be committed and shared, secrets.json is git-ignored and chmod 600.
SECRET_KEYS = ("weatherKey_openweathermap", "weatherKey_weatherapi")
# An older build stored a single OpenWeatherMap key as weatherApiKey; it is carried over on read.


def secrets_path() -> Path:
    override = os.environ.get("IRODORI_SECRETS_FILE")
    return Path(override).expanduser() if override else SHELL_DIR / "secrets.json"


def read_secrets(path: Path) -> dict[str, str]:
    try:
        loaded = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}
    except (OSError, json.JSONDecodeError):
        return {}
    if not isinstance(loaded, dict):
        return {}
    data = {k: v for k, v in loaded.items() if k in SECRET_KEYS and isinstance(v, str)}
    legacy = loaded.get("weatherApiKey")
    if isinstance(legacy, str) and legacy and "weatherKey_openweathermap" not in data:
        data["weatherKey_openweathermap"] = legacy
    return data


def write_secrets(path: Path, data: dict[str, str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".secrets-", suffix=".tmp", dir=str(path.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2, sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_name, path)
    except OSError as exc:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        fail("cannot write {}: {}".format(path, exc))


def secret_main(args: argparse.Namespace) -> int:
    path = secrets_path()
    data = read_secrets(path)
    if args.action == "status":
        print(json.dumps({k: (k in data and data[k] != "") for k in SECRET_KEYS}, sort_keys=True))
        return 0
    if args.key not in SECRET_KEYS:  # also catches a missing key
        fail("unknown secret {!r}".format(args.key))
    if args.action == "clear":
        if args.key in data:
            del data[args.key]
            write_secrets(path, data)
        print("cleared {}".format(args.key))
        return 0
    # set: the value comes from the environment so it never shows up in `ps`
    value = os.environ.get("IRODORI_SECRET_VALUE", "").strip()
    if not value:
        fail("no value given (set IRODORI_SECRET_VALUE)")
    if len(value) > 200 or any(c.isspace() for c in value) or not value.isprintable():
        fail("that does not look like an API key (no spaces, up to 200 characters)")
    data[args.key] = value
    write_secrets(path, data)
    print("saved {}".format(args.key))   # never echo the value
    return 0


def fail(message: str) -> "NoReturn":  # type: ignore[valid-type]
    print("prefsctl: " + message, file=sys.stderr)
    raise SystemExit(1)


def read_prefs(path: Path) -> dict[str, Any]:
    result = dict(DEFAULTS)
    try:
        raw = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return result
    except OSError as exc:
        fail("cannot read {}: {}".format(path, exc))

    try:
        loaded = json.loads(raw)
    except json.JSONDecodeError as exc:
        fail("{} is not valid JSON ({}); keeping saved defaults".format(path, exc.msg))

    if not isinstance(loaded, dict):
        fail("{} must contain a JSON object".format(path))

    for key in DEFAULTS:
        if key in loaded:
            result[key] = loaded[key]
    return result


def write_prefs(path: Path, data: dict[str, Any]) -> None:
    """Write atomically inside the target directory; never leaves a .tmp behind."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".prefs-", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2, sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_name, path)
    except OSError as exc:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        fail("cannot write {}: {}".format(path, exc))


def coerce(key: str, raw: str) -> Any:
    if key in BOOL_KEYS:
        value = raw.strip().lower()
        if value in ("1", "true", "yes", "on"):
            return True
        if value in ("0", "false", "no", "off"):
            return False
        fail("{} must be true or false, got {!r}".format(key, raw))
    if key in CHOICE_KEYS:
        value = raw.strip().lower()
        if value not in CHOICE_KEYS[key]:
            fail("{} must be one of {}, got {!r}".format(key, ", ".join(CHOICE_KEYS[key]), raw))
        return value
    if key in FLOAT_KEYS:
        try:
            value = float(raw)
        except ValueError:
            fail("{} must be a number, got {!r}".format(key, raw))
        lo, hi = FLOAT_KEYS[key]
        if not lo <= value <= hi:
            fail("{} must be between {} and {}, got {}".format(key, lo, hi, value))
        return value
    if key in INT_KEYS:
        try:
            value = int(float(raw))
        except ValueError:
            fail("{} must be a number, got {!r}".format(key, raw))
        if key == "panelOpacity" and not 30 <= value <= 100:
            fail("panelOpacity must be between 30 and 100 (below 30% text stops being readable), got {}".format(value))
        if key == "version" and value < 1:
            fail("version must be >= 1")
        return value
    fail("unknown preference {!r}".format(key))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    get_cmd = sub.add_parser("get", help="print one preference (or all of them)")
    get_cmd.add_argument("key", nargs="?")

    set_cmd = sub.add_parser("set", help="set one preference")
    set_cmd.add_argument("key")
    set_cmd.add_argument("value")

    reset_cmd = sub.add_parser("reset", help="restore one preference (or all) to defaults")
    reset_cmd.add_argument("key", nargs="?")

    sub.add_parser("status", help="print the resolved preferences as JSON")

    secret_cmd = sub.add_parser("secret", help="store / clear an API key in secrets.json (never in preferences.json)")
    secret_cmd.add_argument("action", choices=("set", "clear", "status"))
    secret_cmd.add_argument("key", nargs="?")

    args = parser.parse_args(argv)
    if args.command == "secret":
        return secret_main(args)
    path = prefs_path()
    prefs = read_prefs(path)

    if args.command == "get":
        if args.key is None:
            print(json.dumps(prefs, sort_keys=True))
            return 0
        if args.key not in DEFAULTS:
            fail("unknown preference {!r}".format(args.key))
        print(str(prefs[args.key]).lower() if isinstance(prefs[args.key], bool) else prefs[args.key])
        return 0

    if args.command == "status":
        print(json.dumps(prefs, sort_keys=True))
        return 0

    if args.command == "set":
        value = coerce(args.key, args.value)
        if prefs.get(args.key) == value:
            return 0
        prefs[args.key] = value
        write_prefs(path, prefs)
        print("saved {}={}".format(args.key, value))
        return 0

    # reset
    keys = [args.key] if args.key else list(DEFAULTS)
    for key in keys:
        if key not in DEFAULTS:
            fail("unknown preference {!r}".format(key))
        prefs[key] = DEFAULTS[key]
    write_prefs(path, prefs)
    print("reset " + ", ".join(keys))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        fail("interrupted")
