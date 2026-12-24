#!/usr/bin/env python3
"""focusctl.py -- backend for the Quickshell Focus hub (Pomodoro, notes, files, stats).

Everything prints one JSON document on stdout, so QML just parses it.

  focusctl.py log --kind focus|break --seconds N [--label TEXT] [--preset 25/5]
  focusctl.py stats                       study log + screen time + coach (one document)
  focusctl.py config                      effective focus.json (vault, folders, goals)
  focusctl.py note-add TEXT               append a timestamped bullet to today's Obsidian note
  focusctl.py note-list [--limit N]       today's and recent notes from the vault
  focusctl.py note-open [NAME]            open Obsidian (on today's note when NAME is omitted)
  focusctl.py ls [PATH]                   list a folder (default: first documents folder)
  focusctl.py recent [--limit N]          recently modified documents across the documents folders
  focusctl.py search QUERY [--content]    find files by name (and optionally text) in documents folders
  focusctl.py open PATH                   open a file or folder with xdg-open
  focusctl.py screen                      Zen-browser screen time only

Data lives in ~/.local/state/irodori-focus/ (sessions.jsonl). Settings live in
~/.config/quickshell/focus.json (created on first use, never overwritten). Overrides for tests:

  IRODORI_FOCUS_DIR     alternate state directory
  IRODORI_FOCUS_CONFIG  alternate focus.json
  IRODORI_ZEN_DB        a places.sqlite to read instead of searching ~/.zen
  IRODORI_NO_OPEN=1     never spawn xdg-open (prints what it would open)
  IRODORI_NOW           ISO timestamp used as "now" (tests)

Nothing here ever deletes or edits a file you own, except appending to the Obsidian daily note
that this script creates itself.
"""
from __future__ import annotations

import argparse
import configparser
import datetime as dt
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

HOME = Path.home()
SCRIPT_DIR = Path(__file__).resolve().parent
SHELL_DIR = SCRIPT_DIR.parent

DEFAULT_CONFIG: dict[str, Any] = {
    "vault": "",                       # empty = auto-detect from Obsidian's own config
    "notesFolder": "Irodori",          # folder inside the vault that receives quick notes
    "documents": [str(HOME / "Documents")],
    "dailyGoalMinutes": 120,           # study target for a day
    "entertainmentAllowanceMinutes": 60,
    "catchUpRatio": 0.0,               # 0 = off. e.g. 0.5 adds half a study minute per entertainment minute over the allowance
    "maxTargetMinutes": 360,
    "studyLabels": [],                 # optional: only sessions with these labels count as study
    "browserVisitCapMinutes": 10,      # one page visit never counts for longer than this
}

# domain (suffix) -> (category, nice name)
SITES = {
    "youtube.com": ("video", "YouTube"), "youtu.be": ("video", "YouTube"),
    "netflix.com": ("video", "Netflix"), "twitch.tv": ("video", "Twitch"),
    "primevideo.com": ("video", "Prime Video"), "hotstar.com": ("video", "Hotstar"),
    "instagram.com": ("social", "Instagram"), "facebook.com": ("social", "Facebook"),
    "x.com": ("social", "X"), "twitter.com": ("social", "X"), "reddit.com": ("social", "Reddit"),
    "tiktok.com": ("social", "TikTok"), "discord.com": ("social", "Discord"),
    "web.whatsapp.com": ("social", "WhatsApp"), "linkedin.com": ("social", "LinkedIn"),
    "wikipedia.org": ("study", "Wikipedia"), "github.com": ("study", "GitHub"),
    "stackoverflow.com": ("study", "Stack Overflow"), "khanacademy.org": ("study", "Khan Academy"),
    "coursera.org": ("study", "Coursera"), "arxiv.org": ("study", "arXiv"),
    "docs.python.org": ("study", "Python docs"),
}
TEXT_EXT = {".md", ".txt", ".org", ".rst", ".tex", ".py", ".js", ".ts", ".c", ".cpp", ".h", ".java",
            ".rs", ".go", ".json", ".yaml", ".yml", ".toml", ".csv", ".html", ".css", ".qml", ".lua", ".sh"}


# ------------------------------------------------------------------ helpers
def now() -> dt.datetime:
    raw = os.environ.get("IRODORI_NOW")
    return dt.datetime.fromisoformat(raw) if raw else dt.datetime.now()


def state_dir() -> Path:
    p = Path(os.environ.get("IRODORI_FOCUS_DIR", HOME / ".local" / "state" / "irodori-focus"))
    p.mkdir(parents=True, exist_ok=True)
    return p


def config_path() -> Path:
    return Path(os.environ.get("IRODORI_FOCUS_CONFIG", SHELL_DIR / "focus.json"))


def load_config() -> dict[str, Any]:
    cfg = dict(DEFAULT_CONFIG)
    path = config_path()
    if path.exists():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                cfg.update({k: v for k, v in data.items() if k in DEFAULT_CONFIG})
        except (OSError, json.JSONDecodeError):
            pass
    else:
        try:  # first use: write the defaults so the file is there to edit
            path.write_text(json.dumps(DEFAULT_CONFIG, indent=2) + "\n", encoding="utf-8")
        except OSError:
            pass
    cfg["documents"] = [str(Path(p).expanduser()) for p in (cfg.get("documents") or [])]
    return cfg


def emit(obj: Any) -> None:
    json.dump(obj, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")


def fail(msg: str, code: int = 1) -> None:
    emit({"ok": False, "error": msg})
    raise SystemExit(code)


def open_path(target: str) -> dict[str, Any]:
    if os.environ.get("IRODORI_NO_OPEN"):
        return {"ok": True, "opened": target, "dryRun": True}
    try:
        subprocess.Popen(["xdg-open", target], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except OSError as exc:
        return {"ok": False, "error": "xdg-open failed: {}".format(exc)}
    return {"ok": True, "opened": target}


# ------------------------------------------------------------------ session log
def sessions_file() -> Path:
    return state_dir() / "sessions.jsonl"


def read_sessions() -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    try:
        with sessions_file().open(encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                try:
                    rec = json.loads(line)
                    dt.datetime.fromisoformat(rec["end"])
                    int(rec["seconds"])
                    out.append(rec)
                except (ValueError, KeyError, TypeError):
                    continue  # a damaged line never breaks the stats
    except FileNotFoundError:
        pass
    return out


def cmd_log(args: argparse.Namespace) -> None:
    secs = max(0, min(int(args.seconds), 12 * 3600))
    if secs < 5:
        emit({"ok": True, "skipped": "too short"})
        return
    end = now().replace(microsecond=0)
    rec = {"start": (end - dt.timedelta(seconds=secs)).isoformat(), "end": end.isoformat(),
           "seconds": secs, "kind": "break" if args.kind == "break" else "focus",
           "label": (args.label or "").strip()[:80], "preset": args.preset or ""}
    with sessions_file().open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
    emit({"ok": True, "logged": rec})


# ------------------------------------------------------------------ Zen browser screen time
def find_zen_db() -> Path | None:
    override = os.environ.get("IRODORI_ZEN_DB")
    if override:
        p = Path(override).expanduser()
        return p if p.exists() else None
    roots = [HOME / ".zen", HOME / ".var/app/app.zen_browser.zen/.zen", HOME / ".config/zen"]
    for root in roots:
        ini = root / "profiles.ini"
        if ini.exists():
            cp = configparser.ConfigParser()
            try:
                cp.read(ini, encoding="utf-8")
            except configparser.Error:
                continue
            ranked = []
            for sec in cp.sections():
                if not sec.lower().startswith("profile"):
                    continue
                path = cp.get(sec, "Path", fallback="")
                if not path:
                    continue
                rel = cp.getint(sec, "IsRelative", fallback=1)
                prof = root / path if rel else Path(path)
                db = prof / "places.sqlite"
                if db.exists():
                    ranked.append((cp.getint(sec, "Default", fallback=0), db.stat().st_mtime, db))
            if ranked:
                return sorted(ranked, key=lambda t: (t[0], t[1]), reverse=True)[0][2]
        found = sorted(root.glob("*/places.sqlite"), key=lambda p: p.stat().st_mtime, reverse=True) if root.exists() else []
        if found:
            return found[0]
    return None


def classify(host: str) -> tuple[str, str]:
    host = host.lower().lstrip(".")
    if host.startswith("www."):
        host = host[4:]
    for suffix, val in SITES.items():
        if host == suffix or host.endswith("." + suffix):
            return val
    return ("other", host or "unknown")


def screen_time(cfg: dict[str, Any], days: int = 7) -> dict[str, Any]:
    """Estimate browser time from history. Firefox-family history stores visit *times*, not
    durations, so each visit counts until the next visit (capped), which is an estimate."""
    db = find_zen_db()
    base = {"available": False, "source": "Zen Browser history", "estimate": True}
    if db is None:
        return dict(base, reason="Zen history (places.sqlite) not found", today=[], days=[], todayMinutes={})
    cap = max(1, int(cfg["browserVisitCapMinutes"])) * 60
    since = now().replace(hour=0, minute=0, second=0, microsecond=0) - dt.timedelta(days=days - 1)
    tmpdir = tempfile.mkdtemp(prefix="irodori-places-")
    try:  # Zen keeps the db locked while it runs: read a private copy (plus WAL if present)
        for suffix in ("", "-wal"):
            src = Path(str(db) + suffix)
            if src.exists():
                shutil.copy2(src, Path(tmpdir) / ("places.sqlite" + suffix))
        con = sqlite3.connect("file:{}?mode=ro".format(Path(tmpdir) / "places.sqlite"), uri=True)
        rows = con.execute(
            "SELECT v.visit_date, p.url FROM moz_historyvisits v JOIN moz_places p ON p.id = v.place_id "
            "WHERE v.visit_date >= ? ORDER BY v.visit_date",
            (int(since.timestamp() * 1_000_000),)).fetchall()
        con.close()
    except (sqlite3.Error, OSError) as exc:
        return dict(base, reason="could not read history: {}".format(exc), today=[], days=[], todayMinutes={})
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)

    visits = []
    for micros, url in rows:
        try:
            host = urlparse(url).hostname or ""
        except ValueError:
            continue
        if not host or urlparse(url).scheme not in ("http", "https"):
            continue
        visits.append((dt.datetime.fromtimestamp(micros / 1_000_000), host))

    per_day: dict[str, dict[str, float]] = {}
    for i, (when, host) in enumerate(visits):
        nxt = visits[i + 1][0] if i + 1 < len(visits) else when + dt.timedelta(seconds=60)
        secs = max(15, min((nxt - when).total_seconds(), cap))
        cat, name = classify(host)
        day = per_day.setdefault(when.date().isoformat(), {})
        day[(cat + "|" + name)] = day.get((cat + "|" + name), 0) + secs

    today_key = now().date().isoformat()
    cats = {"video": 0, "social": 0, "study": 0, "other": 0}
    today_sites = []
    for key, secs in per_day.get(today_key, {}).items():
        cat, name = key.split("|", 1)
        cats[cat] += secs
        today_sites.append({"site": name, "category": cat, "minutes": round(secs / 60)})
    today_sites.sort(key=lambda s: -s["minutes"])

    day_list = []
    for n in range(days):
        d = (since + dt.timedelta(days=n)).date().isoformat()
        e = sum(v for k, v in per_day.get(d, {}).items() if k.split("|")[0] in ("video", "social"))
        day_list.append({"date": d, "entertainmentMinutes": round(e / 60),
                         "totalMinutes": round(sum(per_day.get(d, {}).values()) / 60)})
    yt = sum(v for k, v in per_day.get(today_key, {}).items() if k.endswith("|YouTube"))
    return dict(base, available=True, today=today_sites[:8], days=day_list,
                todayMinutes={k: round(v / 60) for k, v in cats.items()},
                youtubeMinutes=round(yt / 60))


# ------------------------------------------------------------------ stats and coach
def is_study(rec: dict[str, Any], cfg: dict[str, Any]) -> bool:
    if rec.get("kind") != "focus":
        return False
    labels = [str(x).lower() for x in cfg.get("studyLabels") or []]
    return not labels or str(rec.get("label", "")).lower() in labels


def build_stats(cfg: dict[str, Any]) -> dict[str, Any]:
    sessions = [s for s in read_sessions() if is_study(s, cfg)]
    today = now().date()
    by_day: dict[str, int] = {}
    by_hour = [0] * 24
    by_label: dict[str, int] = {}
    for s in sessions:
        end = dt.datetime.fromisoformat(s["end"])
        secs = int(s["seconds"])
        by_day[end.date().isoformat()] = by_day.get(end.date().isoformat(), 0) + secs
        if end.date() == today:
            start = end - dt.timedelta(seconds=secs)
            cur = start
            while cur < end:  # spread the session over the hours it covers
                nxt = min(end, cur.replace(minute=0, second=0, microsecond=0) + dt.timedelta(hours=1))
                by_hour[cur.hour] += int((nxt - cur).total_seconds())
                cur = nxt
        if end.date() >= today - dt.timedelta(days=6):
            lab = s.get("label") or "Unlabelled"
            by_label[lab] = by_label.get(lab, 0) + secs
    week = []
    for n in range(6, -1, -1):
        d = today - dt.timedelta(days=n)
        week.append({"date": d.isoformat(), "weekday": d.strftime("%a"), "minutes": round(by_day.get(d.isoformat(), 0) / 60)})
    streak, d = 0, today
    if by_day.get(d.isoformat(), 0) < 60:  # an empty today does not break yesterday's streak
        d -= dt.timedelta(days=1)
    while by_day.get(d.isoformat(), 0) >= 60 * 10:  # a day counts from 10 focused minutes
        streak += 1
        d -= dt.timedelta(days=1)
    today_min = round(by_day.get(today.isoformat(), 0) / 60)
    today_sessions = sum(1 for s in sessions if dt.datetime.fromisoformat(s["end"]).date() == today)
    scr = screen_time(cfg)
    return {
        "ok": True, "generated": now().replace(microsecond=0).isoformat(),
        "todayMinutes": today_min, "todaySessions": today_sessions,
        "weekMinutes": sum(w["minutes"] for w in week), "weekly": week,
        "bestDay": max(week, key=lambda w: w["minutes"]) if any(w["minutes"] for w in week) else None,
        "streakDays": streak, "hours": [round(h / 60) for h in by_hour],
        "labels": [{"label": k, "minutes": round(v / 60)} for k, v in sorted(by_label.items(), key=lambda kv: -kv[1])[:5]],
        "screen": scr, "coach": coach(cfg, today_min, scr),
    }


def coach(cfg: dict[str, Any], studied: int, scr: dict[str, Any]) -> dict[str, Any]:
    goal = int(cfg["dailyGoalMinutes"])
    if not scr.get("available"):
        target = goal
        msg = "Daily goal {} min. Connect Zen history to adjust it for screen time.".format(goal)
        ent = None
    else:
        tm = scr.get("todayMinutes", {})
        ent = int(tm.get("video", 0)) + int(tm.get("social", 0))
        allowance = int(cfg["entertainmentAllowanceMinutes"])
        extra = max(0, ent - allowance)
        target = min(int(cfg["maxTargetMinutes"]), goal + round(extra * float(cfg["catchUpRatio"])))
        yt = int(scr.get("youtubeMinutes", 0))
        if extra > 0:
            lead = "You spent {} min on YouTube and social today".format(ent) if yt else "You spent {} min on video and social today".format(ent)
            msg = "{} ({} over your {} min allowance), so today's study target is {} min.".format(lead, extra, allowance, target)
        else:
            msg = "Entertainment is within your {} min allowance ({} min). Target stays {} min.".format(allowance, ent, target)
    left = max(0, target - studied)
    msg += " Done: {} min, left: {} min.".format(studied, left) if left else " Target reached, nice work."
    return {"targetMinutes": target, "studiedMinutes": studied, "leftMinutes": left,
            "entertainmentMinutes": ent, "progress": round(min(1.0, studied / target), 3) if target else 0, "message": msg}


# ------------------------------------------------------------------ Obsidian notes
def find_vault(cfg: dict[str, Any]) -> Path | None:
    if cfg.get("vault"):
        p = Path(str(cfg["vault"])).expanduser()
        return p if p.is_dir() else None
    for conf in (HOME / ".config/obsidian/obsidian.json", HOME / ".var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"):
        try:
            data = json.loads(conf.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        vaults = [v for v in (data.get("vaults") or {}).values() if isinstance(v, dict) and v.get("path")]
        vaults.sort(key=lambda v: (bool(v.get("open")), v.get("ts", 0)), reverse=True)
        for v in vaults:
            if Path(v["path"]).is_dir():
                return Path(v["path"])
    return None


def note_file(vault: Path, cfg: dict[str, Any], day: dt.date | None = None) -> Path:
    day = day or now().date()
    folder = vault / str(cfg["notesFolder"]).strip("/")
    return folder / (day.isoformat() + ".md")


def cmd_note_add(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    text = " ".join(args.text).strip()
    if not text:
        fail("empty note")
    vault = find_vault(cfg)
    if vault is None:
        fail("no Obsidian vault found: set \"vault\" in focus.json")
    path = note_file(vault, cfg)
    path.parent.mkdir(parents=True, exist_ok=True)
    stamp = now().strftime("%H:%M")
    lines = text.splitlines() or [text]
    bullet = "- {} {}".format(stamp, lines[0]) + "".join("\n  " + ln for ln in lines[1:])
    new = not path.exists()
    with path.open("a", encoding="utf-8") as fh:
        if new:
            fh.write("---\ncreated: {}\ntags: [irodori, quick-notes]\n---\n# {}\n\n".format(now().isoformat(timespec="seconds"), now().date().isoformat()))
        fh.write(bullet + "\n")
    emit({"ok": True, "file": str(path), "vault": vault.name, "created": new})


def cmd_note_list(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    vault = find_vault(cfg)
    if vault is None:
        emit({"ok": False, "error": "no Obsidian vault found", "notes": []})
        return
    folder = vault / str(cfg["notesFolder"]).strip("/")
    files = sorted(folder.glob("*.md"), reverse=True)[: max(1, args.limit)] if folder.is_dir() else []
    notes = []
    for f in files:
        try:
            body = [ln[2:] for ln in f.read_text(encoding="utf-8").splitlines() if ln.startswith("- ")]
        except OSError:
            continue
        notes.append({"date": f.stem, "file": str(f), "items": body[-30:]})
    emit({"ok": True, "vault": vault.name, "folder": str(folder), "notes": notes})


def cmd_note_open(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    vault = find_vault(cfg)
    if vault is None:
        emit(open_path("obsidian://"))
        return
    from urllib.parse import quote
    name = args.name
    if not name:
        p = note_file(vault, cfg)
        name = str(Path(str(cfg["notesFolder"]).strip("/")) / p.stem) if p.exists() else ""
    url = "obsidian://open?vault={}".format(quote(vault.name)) + ("&file={}".format(quote(name)) if name else "")
    emit(open_path(url))


# ------------------------------------------------------------------ files
def entry(p: Path) -> dict[str, Any] | None:
    try:
        st = p.stat()
    except OSError:
        return None
    return {"name": p.name, "path": str(p), "dir": p.is_dir(), "size": 0 if p.is_dir() else st.st_size,
            "modified": dt.datetime.fromtimestamp(st.st_mtime).isoformat(timespec="minutes"), "ext": p.suffix.lower().lstrip(".")}


def allowed_roots(cfg: dict[str, Any]) -> list[Path]:
    roots = [Path(p).resolve() for p in cfg["documents"]]
    vault = find_vault(cfg)
    if vault:
        roots.append(vault.resolve())
    return roots


def inside(path: Path, roots: list[Path]) -> bool:
    rp = path.resolve()
    return any(rp == r or r in rp.parents for r in roots)


def cmd_ls(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    roots = allowed_roots(cfg)
    if not roots:
        fail("no documents folder configured")
    target = Path(args.path).expanduser() if args.path else roots[0]
    if not inside(target, roots):
        fail("outside your documents folders")
    if not target.is_dir():
        fail("not a folder: {}".format(target))
    items = [e for e in (entry(p) for p in target.iterdir() if not p.name.startswith(".")) if e]
    items.sort(key=lambda e: (not e["dir"], e["name"].lower()))
    root = next((r for r in roots if r == target.resolve() or r in target.resolve().parents), roots[0])
    parent = str(target.parent) if target.resolve() != root else ""
    emit({"ok": True, "path": str(target), "parent": parent, "root": str(root), "items": items[:300], "truncated": len(items) > 300})


def walk_docs(cfg: dict[str, Any], max_files: int = 20000):
    seen = 0
    for root in allowed_roots(cfg):
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
            for fn in filenames:
                if fn.startswith("."):
                    continue
                seen += 1
                if seen > max_files:
                    return
                yield Path(dirpath) / fn


def cmd_recent(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    files = []
    for p in walk_docs(cfg):
        try:
            files.append((p.stat().st_mtime, p))
        except OSError:
            continue
    files.sort(key=lambda t: t[0], reverse=True)
    emit({"ok": True, "items": [e for e in (entry(p) for _, p in files[: max(1, args.limit)]) if e]})


def cmd_search(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    q = " ".join(args.query).strip().lower()
    if not q:
        emit({"ok": True, "items": []})
        return
    hits, content_hits = [], []
    for p in walk_docs(cfg):
        name = p.name.lower()
        if q in name:
            e = entry(p)
            if e:
                e["match"] = "name"
                hits.append((0 if name.startswith(q) else 1, e))
        elif args.content and p.suffix.lower() in TEXT_EXT:
            try:
                if p.stat().st_size > 1_000_000:
                    continue
                with p.open(encoding="utf-8", errors="ignore") as fh:
                    for n, line in enumerate(fh, 1):
                        if q in line.lower():
                            e = entry(p)
                            if e:
                                e["match"] = "content"
                                e["snippet"] = line.strip()[:140]
                                e["line"] = n
                                content_hits.append(e)
                            break
            except OSError:
                continue
        if len(hits) + len(content_hits) >= 200:
            break
    hits.sort(key=lambda t: (t[0], t[1]["name"].lower()))
    emit({"ok": True, "items": ([e for _, e in hits] + content_hits)[:60]})


def cmd_open(args: argparse.Namespace, cfg: dict[str, Any]) -> None:
    p = Path(args.path).expanduser()
    if not inside(p, allowed_roots(cfg)):
        fail("outside your documents folders")
    emit(open_path(str(p)))


# ------------------------------------------------------------------ main
def main(argv: list[str] | None = None) -> None:
    ap = argparse.ArgumentParser(prog="focusctl.py", description="Focus hub backend")
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("log"); s.add_argument("--kind", default="focus"); s.add_argument("--seconds", type=int, required=True)
    s.add_argument("--label", default=""); s.add_argument("--preset", default="")
    sub.add_parser("stats"); sub.add_parser("config"); sub.add_parser("screen")
    s = sub.add_parser("note-add"); s.add_argument("text", nargs="+")
    s = sub.add_parser("note-list"); s.add_argument("--limit", type=int, default=7)
    s = sub.add_parser("note-open"); s.add_argument("name", nargs="?", default="")
    s = sub.add_parser("ls"); s.add_argument("path", nargs="?", default="")
    s = sub.add_parser("recent"); s.add_argument("--limit", type=int, default=12)
    s = sub.add_parser("search"); s.add_argument("query", nargs="+"); s.add_argument("--content", action="store_true")
    s = sub.add_parser("open"); s.add_argument("path")
    args = ap.parse_args(argv)
    cfg = load_config()
    if args.cmd == "log":
        cmd_log(args)
    elif args.cmd == "stats":
        emit(build_stats(cfg))
    elif args.cmd == "screen":
        emit(screen_time(cfg))
    elif args.cmd == "config":
        vault = find_vault(cfg)
        emit(dict(cfg, ok=True, vaultResolved=str(vault) if vault else "", vaultName=vault.name if vault else ""))
    elif args.cmd == "note-add":
        cmd_note_add(args, cfg)
    elif args.cmd == "note-list":
        cmd_note_list(args, cfg)
    elif args.cmd == "note-open":
        cmd_note_open(args, cfg)
    elif args.cmd == "ls":
        cmd_ls(args, cfg)
    elif args.cmd == "recent":
        cmd_recent(args, cfg)
    elif args.cmd == "search":
        cmd_search(args, cfg)
    elif args.cmd == "open":
        cmd_open(args, cfg)


if __name__ == "__main__":
    main()
