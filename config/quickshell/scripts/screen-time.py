#!/usr/bin/env python3
"""Track display-awake time and foreground-app usage for a Hyprland session."""
from __future__ import annotations

import datetime as dt
import json
import os
import pathlib
import socket
import subprocess
import time
import sys

STATE_DIR = pathlib.Path.home() / ".local" / "state"
STATE_FILE = STATE_DIR / "quickshell-screen-time.json"
HISTORY_FILE = STATE_DIR / "quickshell-screen-time-history.json"
CLEAR_MARKER = STATE_DIR / "quickshell-screen-time-clear.request"
POLL_SECONDS = 1.0
MAX_APPS = 8
MAX_HISTORY_DAYS = 30
AUTO_CLEAR_DAYS = 30
AUTO_CLEAR_FILE = STATE_DIR / "quickshell-screen-time-auto-clear-date.txt"
SLOW_SECONDS = 5.0  # how often the multi-day (week/month/year) rows are rebuilt


def fresh_state(day: str) -> dict:
    return {
        "date": day,
        "hours": [0] * 24,
        "half_hours": [0] * 48,
        "total_seconds": 0,
        "app_usage": {},
    }


def normalize_state(data: dict) -> dict:
    day = str(data.get("date") or dt.date.today().isoformat())
    hours = data.get("hours")
    half_hours = data.get("half_hours")
    apps = data.get("app_usage", {})
    if not isinstance(hours, list) or len(hours) != 24:
        hours = [0] * 24
    if not isinstance(half_hours, list) or len(half_hours) != 48:
        half_hours = [0] * 48
    if not isinstance(apps, dict):
        apps = {}
    clean_apps = {}
    for app_id, entry in apps.items():
        if not isinstance(entry, dict):
            continue
        values = entry.get("hours", [])
        if not isinstance(values, list) or len(values) != 24:
            values = [0] * 24
        clean_apps[str(app_id)] = {
            "name": str(entry.get("name") or friendly_name(str(app_id))),
            "hours": [max(0, int(v)) for v in values],
        }
    return {
        "date": day,
        "hours": [max(0, int(v)) for v in hours],
        "half_hours": [max(0, int(v)) for v in half_hours],
        "total_seconds": max(0, int(data.get("total_seconds", sum(hours)))),
        "app_usage": clean_apps,
    }


def load_state() -> dict:
    try:
        data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return normalize_state(data)
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        pass
    return fresh_state(dt.date.today().isoformat())


def auto_clear_due(today: dt.date) -> bool:
    """Return True when the 30-day collection period has elapsed."""
    try:
        started = dt.date.fromisoformat(AUTO_CLEAR_FILE.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        # First run after this update: start a fresh 30-day retention cycle.
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        AUTO_CLEAR_FILE.write_text(today.isoformat(), encoding="utf-8")
        return False
    return (today - started).days >= AUTO_CLEAR_DAYS


def start_auto_clear_cycle(today: dt.date) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    AUTO_CLEAR_FILE.write_text(today.isoformat(), encoding="utf-8")


def clear_all_tracking_data(today: dt.date) -> tuple[dict, list[dict]]:
    """Reset current and archived screen-time records, preserving other app data."""
    state = fresh_state(today.isoformat())
    history: list[dict] = []
    save_state(state)
    save_json(HISTORY_FILE, history)
    start_auto_clear_cycle(today)
    return state, history


def load_history() -> list[dict]:
    try:
        data = json.loads(HISTORY_FILE.read_text(encoding="utf-8"))
        if isinstance(data, list):
            cleaned = []
            for item in data:
                if not isinstance(item, dict) or not item.get("date"):
                    continue
                apps = item.get("app_usage", {})
                if not isinstance(apps, dict):
                    apps = {}
                cleaned.append({
                    "date": str(item["date"]),
                    "total_seconds": max(0, int(item.get("total_seconds", 0))),
                    "app_usage": apps,
                })
            return cleaned[-MAX_HISTORY_DAYS:]
    except (OSError, ValueError, TypeError, KeyError, json.JSONDecodeError):
        pass
    return []


def save_json(path: pathlib.Path, data: object) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
    temporary.replace(path)


def save_state(state: dict) -> None:
    save_json(STATE_FILE, state)


def archive_day(state: dict, history: list[dict]) -> None:
    if state.get("total_seconds", 0) <= 0:
        return
    record = {
        "date": state["date"],
        "total_seconds": int(state["total_seconds"]),
        "app_usage": state.get("app_usage", {}),
    }
    for index, old in enumerate(history):
        if old.get("date") == record["date"]:
            history[index] = record
            break
    else:
        history.append(record)
    history.sort(key=lambda item: item["date"])
    del history[:-MAX_HISTORY_DAYS]
    save_json(HISTORY_FILE, history)


def average_seconds(state: dict, history: list[dict]) -> int:
    days = {item["date"]: int(item["total_seconds"]) for item in history}
    if state.get("total_seconds", 0) > 0:
        days[state["date"]] = int(state["total_seconds"])
    if not days:
        return 0
    return round(sum(days.values()) / len(days))


def run_json(command: list[str], timeout: float = 2.0):
    try:
        result = subprocess.run(command, check=True, capture_output=True, text=True, timeout=timeout)
        return json.loads(result.stdout)
    except (subprocess.SubprocessError, OSError, ValueError, TypeError):
        return None


def _hypr_socket() -> str | None:
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not sig or not runtime:
        return None
    path = os.path.join(runtime, "hypr", sig, ".socket.sock")
    return path if os.path.exists(path) else None


HYPR_SOCKET = _hypr_socket()


def hypr_json(what: str):
    """Query Hyprland ('monitors', 'activewindow') over its socket; fall back to hyprctl."""
    global HYPR_SOCKET
    if HYPR_SOCKET:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
                sock.settimeout(1.0)
                sock.connect(HYPR_SOCKET)
                sock.sendall(("j/" + what).encode())
                chunks = []
                while True:
                    chunk = sock.recv(65536)
                    if not chunk:
                        break
                    chunks.append(chunk)
            return json.loads(b"".join(chunks))
        except (OSError, ValueError):
            HYPR_SOCKET = None  # stop retrying a dead socket; hyprctl takes over
    return run_json(["hyprctl", what, "-j"])


def display_is_awake() -> bool:
    monitors = hypr_json("monitors")
    if not isinstance(monitors, list) or not monitors:
        return False
    return any(bool(monitor.get("dpmsStatus", True)) for monitor in monitors)


_KNOWN_APPS = {
        "spotify": "Spotify",
        "zen": "Zen Browser",
        "zen-browser": "Zen Browser",
        "app.zen_browser.zen": "Zen Browser",
        "firefox": "Firefox",
        "org.mozilla.firefox": "Firefox",
        "chromium": "Chromium",
        "google-chrome": "Google Chrome",
        "code": "Visual Studio Code",
        "codium": "VSCodium",
        "kitty": "Kitty",
        "org.gnome.nautilus": "Files",
        "thunar": "Thunar",
        "discord": "Discord",
        "telegramdesktop": "Telegram",
        "obsidian": "Obsidian",
}


def friendly_name(app_id: str) -> str:
    key = app_id.strip().lower()
    if key in _KNOWN_APPS:
        return _KNOWN_APPS[key]
    leaf = key.rsplit(".", 1)[-1]
    return leaf.replace("_", " ").replace("-", " ").title()[:40] or app_id


def foreground_app() -> tuple[str, str] | None:
    window = hypr_json("activewindow")
    if not isinstance(window, dict):
        return None
    app_id = str(window.get("class") or window.get("initialClass") or "").strip()
    if not app_id or app_id.lower() in {"quickshell", "org.quickshell"}:
        return None
    return app_id, friendly_name(app_id)


def formatted(seconds: int) -> str:
    hours, rem = divmod(max(0, seconds), 3600)
    minutes, secs = divmod(rem, 60)
    return f"{hours:02d}:{minutes:02d}:{secs:02d}"


def rows_from_days(days: list[dict]) -> list[dict]:
    combined: dict[str, dict] = {}
    for day in days:
        apps = day.get("app_usage", {})
        if not isinstance(apps, dict):
            continue
        for app_id, entry in apps.items():
            if not isinstance(entry, dict):
                continue
            target = combined.setdefault(app_id, {
                "id": app_id,
                "name": str(entry.get("name") or friendly_name(app_id)),
                "hours": [0] * 24,
                "total_seconds": 0,
            })
            values = entry.get("hours", [])
            if isinstance(values, list):
                for index, value in enumerate(values[:24]):
                    target["hours"][index] += max(0, int(value or 0))
                    target["total_seconds"] += max(0, int(value or 0))
    rows = list(combined.values())
    rows.sort(key=lambda row: row["total_seconds"], reverse=True)
    total = sum(row["total_seconds"] for row in rows) or 1
    for row in rows:
        row["share"] = row["total_seconds"] / total
    return rows[:MAX_APPS]


def period_rows(state: dict, history: list[dict], today: dt.date) -> dict:
    current = {
        "date": state["date"],
        "total_seconds": state.get("total_seconds", 0),
        "app_usage": state.get("app_usage", {}),
    }
    records = {item["date"]: item for item in history}
    records[state["date"]] = current
    all_days = list(records.values())

    def within(start: dt.date, end: dt.date) -> list[dict]:
        selected = []
        for item in all_days:
            try:
                day = dt.date.fromisoformat(item["date"])
            except (ValueError, TypeError):
                continue
            if start <= day <= end:
                selected.append(item)
        return selected

    week_start = today - dt.timedelta(days=6)
    month_start = today.replace(day=1)
    year_start = today.replace(month=1, day=1)
    return {
        "weekly": rows_from_days(within(week_start, today)),
        "monthly": rows_from_days(within(month_start, today)),
        "yearly": rows_from_days(within(year_start, today)),
    }


class SlowCache:
    """Week/month/year rows and the average only need refreshing every few seconds."""

    def __init__(self) -> None:
        self.rows: dict | None = None
        self.average = 0
        self.at = 0.0

    def invalidate(self) -> None:
        self.rows = None


def emit(state: dict, history: list[dict], cache: SlowCache, now: float) -> None:
    payload = dict(state)
    payload["formatted"] = formatted(state["total_seconds"])
    current = {"date": state["date"], "total_seconds": state.get("total_seconds", 0), "app_usage": state.get("app_usage", {})}
    live = rows_from_days([current])
    if cache.rows is None or now - cache.at >= SLOW_SECONDS:
        cache.rows = period_rows(state, history, dt.date.today())
        cache.average = average_seconds(state, history)
        cache.at = now
    payload["average_seconds"] = cache.average
    payload["app_rows"] = live
    payload["period_rows"] = {"hourly": live, "daily": live, **cache.rows}
    print(json.dumps(payload, separators=(",", ":")), flush=True)


def main() -> None:
    if len(sys.argv) > 1 and sys.argv[1] == "--clear":
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        CLEAR_MARKER.write_text("clear\n", encoding="utf-8")
        return

    today_date = dt.date.today()
    today = today_date.isoformat()
    if auto_clear_due(today_date):
        state, history = clear_all_tracking_data(today_date)
    else:
        history = load_history()
        # Keep a strict rolling 30-day cap even if the tracker was not running.
        cutoff = today_date - dt.timedelta(days=AUTO_CLEAR_DAYS - 1)
        history = [item for item in history if item.get("date", "") >= cutoff.isoformat()]
        save_json(HISTORY_FILE, history)
        state = load_state()
    if state["date"] != today:
        archive_day(state, history)
        state = fresh_state(today)
        save_state(state)

    last_save = time.monotonic()
    last_tick = time.monotonic()
    carry = 0.0
    cache = SlowCache()
    auto_checked_on = today_date  # auto_clear_due() already ran above for today

    while True:
        now = dt.datetime.now()
        if CLEAR_MARKER.exists():
            try:
                CLEAR_MARKER.unlink()
            except OSError:
                pass
            state, history = clear_all_tracking_data(now.date())
            last_save = time.monotonic()
            cache.invalidate()

        # The 30-day cycle is measured in whole days: check once per day, not every second.
        if now.date() != auto_checked_on:
            auto_checked_on = now.date()
            if auto_clear_due(now.date()):
                state, history = clear_all_tracking_data(now.date())
                last_save = time.monotonic()
                cache.invalidate()

        day = now.date().isoformat()
        if day != state["date"]:
            archive_day(state, history)
            state = fresh_state(day)
            save_state(state)
            cache.invalidate()

        awake = display_is_awake()
        app = foreground_app() if awake else None
        current = time.monotonic()
        elapsed = max(0.0, min(2.0, current - last_tick))
        last_tick = current
        if awake:
            carry += elapsed
        seconds = int(carry)
        carry -= seconds

        if seconds:
            hour_index = now.hour
            half_hour_index = now.hour * 2 + (1 if now.minute >= 30 else 0)
            state["hours"][hour_index] += seconds
            state["half_hours"][half_hour_index] += seconds
            state["total_seconds"] += seconds
            if app:
                app_id, app_name = app
                entry = state["app_usage"].setdefault(app_id, {"name": app_name, "hours": [0] * 24})
                entry["name"] = app_name
                entry["hours"][hour_index] += seconds

        emit(state, history, cache, current)
        if current - last_save >= 5:
            save_state(state)
            last_save = current
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
