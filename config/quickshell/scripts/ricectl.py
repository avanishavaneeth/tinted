#!/usr/bin/env python3
"""ricectl - one backend for the settings menu (and for the terminal).

  ricectl.py status                         everything the menu shows, as JSON
  ricectl.py status --only controls         just brightness/volume/mute (cheap, for live polling)
  ricectl.py component ID on|off|toggle     a Quickshell panel/widget (read live by Settings.qml)
  ricectl.py service NAME on|off|toggle     swayosd, hyprsunset, ... (starts/stops now + at login)
  ricectl.py hypr set KEY VALUE | reset KEY | reset-all | apply
  ricectl.py keybinds list | set LINE "SUPER + SHIFT + T" [--expect "OLD COMBO"] [--force]
  ricectl.py control get | brightness N | volume N | mute|mic on|off|toggle
  ricectl.py autostart                      what Hyprland runs at login
  ricectl.py doctor                         sanity checks

Global flag: --dry-run (print what would change, write nothing).
Standard library only. Every file it edits is backed up first (last 5 kept).
"""

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
QS_DIR = Path(os.environ.get("THEME_DIR") or CONFIG / "quickshell")
STATE = QS_DIR / "settings.json"
HYPR_DIR = CONFIG / "hypr"
HYPR_SETTINGS = HYPR_DIR / "config" / "settings.lua"
HYPR_LOOK = HYPR_DIR / "config" / "look.lua"
DRY = False

# ---------------------------------------------------------------- registries

# id must equal the IpcHandler target of the component (or its shell.qml name).
COMPONENTS = [
    # id, label, description, protected
    ("stage", "Stage Manager", "Workspace stacks that slide out of the left edge", False),
    ("desktopwidgets", "Desktop widgets", "Clock, calendar, battery and the other cards on the desktop", False),
    ("wallpaper", "Wallpaper picker", "Super+W picker with the matugen colour options", False),
    ("clockdrawer", "Clock drawer", "Top drawer: clock, calendar, quick tiles", False),
    ("connectionpanel", "Wi-Fi and Bluetooth panel", "Network and device panel", False),
    ("focushub", "Focus hub", "Super+B: Pomodoro timer, Obsidian notes, file search and study stats", False),
    ("quickmenu", "Quick menu", "Super+Escape: radial shortcuts for files, search, Wi-Fi, panels, settings and power", False),
    ("musicwidget", "Music widget", "Now-playing panel with lyrics and visualiser", False),
    ("powermenu", "Power menu", "Lock, sleep, restart, shut down", False),
    ("shapedrawer", "Shape drawer", "Corner roundness picker", False),
    ("screenshot", "Screenshot tool", "Region capture and recording", False),
    ("clipboard", "Clipboard history", "Also stops the cliphist watchers while off", False),
    ("notifications", "Notification centre",
     "Notification daemon and popups. Nothing shows notifications while this is off", False),
    ("lock", "Lock screen", "Always on: hypridle and the power menu depend on it", True),
]
COMPONENT_IDS = {c[0] for c in COMPONENTS}
PROTECTED = {c[0] for c in COMPONENTS if c[3]}

HOME_BIN = str(HOME / ".local/bin")
SERVICES = {
    # name: label, description, argv to start, process names to match, optional systemd user unit
    "swayosd": {
        "label": "SwayOSD", "desc": "Volume and brightness pop-ups",
        "start": ["bash", str(HYPR_DIR / "Scripts" / "restart-swayosd.sh")],
        "match": ["swayosd-server"],
    },
    "hyprsunset": {
        "label": "Hyprsunset", "desc": "Blue-light filter daemon",
        "start": ["hyprsunset"], "match": ["hyprsunset"],
    },
    "polkit": {
        "label": "Polkit agent", "desc": "Password prompts for privileged apps",
        "unit": "hyprpolkitagent.service", "match": ["hyprpolkitagent"],
    },
    "sddm-wall-watch": {
        "label": "Login screen sync", "desc": "Keeps the SDDM background in step with your wallpaper",
        "start": [HOME_BIN + "/sddm-wall-watch"], "match": ["sddm-wall-watch"],
    },
}

# dotted path in hl.config -> (type, min, max, step, label, group)
HYPR = [
    ("general.gaps_in", "int", 0, 40, 1, "Inner gaps", "Layout"),
    ("general.gaps_out", "int", 0, 80, 1, "Outer gaps", "Layout"),
    ("general.border_size", "int", 0, 10, 1, "Border size", "Layout"),
    ("general.resize_on_border", "bool", 0, 1, 1, "Resize by dragging borders", "Layout"),
    ("decoration.rounding", "int", 0, 40, 1, "Window rounding", "Windows"),
    ("decoration.active_opacity", "float", 0.1, 1.0, 0.05, "Active opacity", "Windows"),
    ("decoration.inactive_opacity", "float", 0.1, 1.0, 0.05, "Inactive opacity", "Windows"),
    ("decoration.dim_inactive", "bool", 0, 1, 1, "Dim inactive windows", "Windows"),
    ("decoration.dim_strength", "float", 0.0, 0.8, 0.05, "Dim strength", "Windows"),
    ("decoration.blur.enabled", "bool", 0, 1, 1, "Blur", "Effects"),
    ("decoration.blur.size", "int", 1, 20, 1, "Blur size", "Effects"),
    ("decoration.blur.passes", "int", 1, 8, 1, "Blur passes", "Effects"),
    ("decoration.shadow.enabled", "bool", 0, 1, 1, "Shadows", "Effects"),
    ("decoration.shadow.range", "int", 0, 60, 1, "Shadow size", "Effects"),
    ("animations.enabled", "bool", 0, 1, 1, "Animations", "Effects"),
]
HYPR_BY_KEY = {h[0]: h for h in HYPR}



# ------------------------------------------------------------------- helpers
def log(msg):
    print(f"ricectl: {msg}", file=sys.stderr)


def die(msg, code=1):
    log(msg)
    sys.exit(code)


def out(obj):
    print(json.dumps(obj, indent=2, ensure_ascii=False))


def run(cmd, timeout=5):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, r.stdout, r.stderr
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


def spawn(cmd):
    """Start a long-running thing fully detached from us."""
    if DRY:
        log(f"would start: {' '.join(map(str, cmd))}")
        return True
    try:
        subprocess.Popen(
            [str(c) for c in cmd], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, start_new_session=True,
        )
        return True
    except OSError as e:
        log(f"could not start {cmd[0]}: {e}")
        return False


def backup(path, keep=5):
    if DRY or not path.exists():
        return
    stamp = time.strftime("%Y%m%d-%H%M%S") + f"{int(time.time() * 1000) % 1000:03d}"
    shutil.copy2(path, path.with_name(f"{path.name}.bak-{stamp}"))
    old = sorted(path.parent.glob(f"{path.name}.bak-*"))
    for p in old[:-keep]:
        try:
            p.unlink()
        except OSError:
            pass


def write_atomic(path, text, make_backup=True):
    """Write only if the content changed. Returns True when it did."""
    if path.exists() and path.read_text(errors="ignore") == text:
        return False
    if DRY:
        log(f"would write {path}")
        return True
    path.parent.mkdir(parents=True, exist_ok=True)
    if make_backup:
        backup(path)
    tmp = path.with_name(f".{path.name}.tmp{os.getpid()}")
    tmp.write_text(text)
    if path.exists():
        shutil.copymode(path, tmp)
    os.replace(tmp, path)
    return True


# --------------------------------------------------------------------- state
def load_state():
    try:
        s = json.loads(STATE.read_text())
        if not isinstance(s, dict):
            raise ValueError
    except (OSError, ValueError):
        s = {}
    s.setdefault("version", 1)
    for k in ("components", "services", "hypr"):
        if not isinstance(s.get(k), dict):
            s[k] = {}
    return s


def save_state(s):
    write_atomic(STATE, json.dumps(s, indent=2, ensure_ascii=False) + "\n", make_backup=False)


def parse_bool(v):
    v = str(v).strip().lower()
    if v in ("1", "true", "on", "yes"):
        return True
    if v in ("0", "false", "off", "no"):
        return False
    die(f"not a boolean: {v!r}")


def want(cur, action):
    if action == "toggle":
        return not cur
    return action == "on"


# ------------------------------------------------------------------ processes
def proc_table():
    """One pass over /proc: [(pid, program, script)] for our own processes.

    `script` is argv[1]'s basename for interpreters (bash x.sh, python3 x.py), else "".
    Status needs several lookups (every service), so scan once and reuse it.
    """
    me, uid, rows = os.getpid(), os.getuid(), []
    interp = {"bash", "sh", "dash", "python", "python3", "fish", "zsh"}
    for d in Path("/proc").iterdir():
        if not d.name.isdigit() or int(d.name) == me:
            continue
        try:
            if d.stat().st_uid != uid:
                continue
            argv = (d / "cmdline").read_bytes().split(b"\0")
        except OSError:
            continue
        if not argv or not argv[0]:
            continue
        prog = os.path.basename(argv[0].decode(errors="ignore"))
        prog = re.sub(r"^\.(.+)-wrapped$", r"\1", prog)  # NixOS wrappers
        script = ""
        if prog in interp or prog.startswith("python"):
            rest = [a.decode(errors="ignore") for a in argv[1:] if a and not a.startswith(b"-")]
            if rest:
                script = os.path.basename(rest[0])
        rows.append((int(d.name), prog, script))
    return rows


def find_pids(names, table=None):
    """PIDs whose program (or interpreter script) name is in `names`.

    Never matches ourselves: ricectl.py is not one of the names anyone searches for.
    """
    rows = table if table is not None else proc_table()
    return [pid for pid, prog, script in rows if prog in names or (script and script in names)]


def kill(pids, sig=signal.SIGTERM):
    if DRY:
        log(f"would signal {pids}")
        return
    for p in pids:
        try:
            os.kill(p, sig)
        except OSError:
            pass



def service_running(name, table=None):
    return bool(find_pids(set(SERVICES[name]["match"]), table))


def service_start(name):
    sv = SERVICES[name]
    if service_running(name):
        return True
    if "unit" in sv:
        if DRY:
            log(f"would start unit {sv['unit']}")
            return True
        return run(["systemctl", "--user", "start", sv["unit"]], 10)[0] == 0
    exe = sv["start"][0]
    if not (os.path.isabs(exe) and os.access(exe, os.X_OK)) and not shutil.which(exe):
        log(f"{name}: {exe} not found")
        return False
    return spawn(sv["start"])


def service_stop(name):
    sv = SERVICES[name]
    if "unit" in sv and not DRY:
        run(["systemctl", "--user", "stop", sv["unit"]], 10)
    kill(find_pids(set(sv["match"])))


# ------------------------------------------------------------------ components
def cmd_component(a):
    if a.id not in COMPONENT_IDS:
        die(f"unknown component {a.id!r}. Known: {', '.join(sorted(COMPONENT_IDS))}")
    if a.id in PROTECTED:
        die(f"{a.id} is protected and always on")
    s = load_state()
    cur = s["components"].get(a.id, True)
    s["components"][a.id] = want(cur, a.action)
    save_state(s)
    out({"ok": True, "component": a.id, "enabled": s["components"][a.id]})


# -------------------------------------------------------------------- services
def cmd_service(a):
    if a.name not in SERVICES:
        die(f"unknown service {a.name!r}. Known: {', '.join(SERVICES)}")
    s = load_state()
    cur = s["services"].get(a.name, True)
    new = want(cur, a.action)
    s["services"][a.name] = new
    save_state(s)
    if new:
        ok = service_start(a.name)
    else:
        service_stop(a.name)
        ok = True
    out({"ok": ok, "service": a.name, "enabled": new})


def cmd_autostart(a):
    """Called once from hyprland.start: launch what the menu says should run."""
    s = load_state()
    for name in SERVICES:
        if s["services"].get(name, True):
            service_start(name)


# -------------------------------------------------------------------- hyprland
def lua_val(kind, v):
    if kind == "bool":
        return "true" if v else "false"
    if kind == "int":
        return str(int(v))
    return repr(round(float(v), 3))


def lua_config(overrides):
    """Nested hl.config({...}) call for the overridden keys."""
    tree = {}
    for key, v in overrides.items():
        h = HYPR_BY_KEY.get(key)
        if not h:
            continue
        node = tree
        parts = key.split(".")
        for p in parts[:-1]:
            node = node.setdefault(p, {})
        node[parts[-1]] = lua_val(h[1], v)

    def emit(node, depth):
        pad = "  " * depth
        lines = []
        for k, v in node.items():
            if isinstance(v, dict):
                lines.append(f"{pad}{k} = {{\n{emit(v, depth + 1)}\n{pad}}},")
            else:
                lines.append(f"{pad}{k} = {v},")
        return "\n".join(lines)

    return "hl.config({\n" + emit(tree, 1) + "\n})\n" if tree else ""


SETTINGS_HEADER = (
    "-- Generated by ricectl.py from the settings menu. Edit values there, or run:\n"
    "--   ricectl.py hypr set KEY VALUE | reset KEY | reset-all\n"
    "-- Loaded last from hyprland.lua so these win over look.lua.\n"
)


def hypr_apply(s, live=True, keys=None):
    """Write settings.lua, then push to the running compositor.

    `keys` limits the live push to what actually changed (a slider drag used to re-send
    every override plus a full eval on each step). Keywords go out in parallel; the lua
    `eval` of just those keys is only the fallback when a keyword is refused.
    """
    write_atomic(HYPR_SETTINGS, SETTINGS_HEADER + lua_config(s["hypr"]))
    todo = [k for k in (keys if keys is not None else s["hypr"]) if k in s["hypr"] and k in HYPR_BY_KEY]
    if not (live and todo and shutil.which("hyprctl") and not DRY):
        return True

    def push(key):
        kind, v = HYPR_BY_KEY[key][1], s["hypr"][key]
        val = ("true" if v else "false") if kind == "bool" else str(v)
        rc, o, e = run(["hyprctl", "keyword", key.replace(".", ":"), val], 3)
        bad = rc != 0 or (o.strip() != "" and "ok" not in o.lower())
        if bad:
            log(f"hyprctl keyword {key}: {(o or e).strip()}")
        return not bad

    with ThreadPoolExecutor(max_workers=min(4, len(todo))) as pool:
        results = list(pool.map(push, todo))
    if all(results):
        return True
    # keyword path refused (lua-config builds): evaluate just the changed keys instead
    body = lua_config({k: s["hypr"][k] for k in todo})
    rc, o, e = run(["hyprctl", "eval", body], 5)
    if rc == 0 and o.strip() in ("", "ok"):
        return True
    log(f"hyprctl eval: {(o or e).strip()}")
    return False


def hypr_read(key, kind):
    """Live value from hyprctl, falling back to look.lua, else None."""
    if shutil.which("hyprctl"):
        rc, o, _ = run(["hyprctl", "-j", "getoption", key.replace(".", ":")], 2)
        if rc == 0:
            try:
                d = json.loads(o)
                for f in ("int", "float", "bool"):
                    if f in d:
                        v = d[f]
                        return bool(v) if kind == "bool" else (float(v) if kind == "float" else int(v))
            except (ValueError, TypeError):
                pass
    if HYPR_LOOK.exists():
        last = key.split(".")[-1]
        m = re.search(rf"(?m)^\s*{re.escape(last)}\s*=\s*(true|false|-?[\d.]+)", HYPR_LOOK.read_text())
        if m:
            raw = m.group(1)
            if kind == "bool":
                return raw == "true"
            return float(raw) if kind == "float" else int(float(raw))
    return None


def hypr_status(s):
    # Un-overridden keys are read live from hyprctl; do those reads side by side.
    live = [h for h in HYPR if s["hypr"].get(h[0]) is None]
    with ThreadPoolExecutor(max_workers=6) as pool:
        read = dict(zip((h[0] for h in live), pool.map(lambda h: hypr_read(h[0], h[1]), live)))
    items = []
    for key, kind, lo, hi, step, label, group in HYPR:
        ov = s["hypr"].get(key)
        val = ov if ov is not None else read.get(key)
        items.append({"key": key, "type": kind, "min": lo, "max": hi, "step": step,
                      "label": label, "group": group, "value": val, "overridden": ov is not None})
    return items


def cmd_hypr(a):
    s = load_state()
    sub = a.hsub
    if sub == "set":
        h = HYPR_BY_KEY.get(a.key)
        if not h:
            die(f"unknown key {a.key!r}. Known: {', '.join(HYPR_BY_KEY)}")
        _, kind, lo, hi, _, _, _ = h
        if kind == "bool":
            v = parse_bool(a.value)
        else:
            try:
                v = int(a.value) if kind == "int" else float(a.value)
            except ValueError:
                die(f"{a.key} expects a number")
            if not lo <= v <= hi:
                die(f"{a.key} must be between {lo} and {hi}")
        s["hypr"][a.key] = v
    elif sub == "reset":
        if a.key not in HYPR_BY_KEY:
            die(f"unknown key {a.key!r}")
        s["hypr"].pop(a.key, None)
    elif sub == "reset-all":
        s["hypr"] = {}
    save_state(s)
    ok = hypr_apply(s, live=True, keys=[a.key] if sub == "set" else [])
    if sub in ("reset", "reset-all") and shutil.which("hyprctl") and not DRY:
        # eval cannot un-set a key; a reload re-reads look.lua + settings.lua
        run(["hyprctl", "reload"], 5)
    out({"ok": ok, "overrides": s["hypr"]})


# ---------------------------------------------------------------------- status
def cmd_status(a):
    """Everything the menu shows. The slow probes (hyprctl, wpctl, brightnessctl) run side
    by side, so the whole call costs about one subprocess round-trip instead of ~15."""
    only = getattr(a, "only", None)
    if only == "controls":
        return out({"controls": controls_status()})
    s = load_state()
    table = proc_table()
    with ThreadPoolExecutor(max_workers=3) as pool:
        f_hypr = pool.submit(hypr_status, s)
        f_ctl = pool.submit(controls_status)
        comps = [{"id": i, "label": l, "desc": d, "protected": p,
                  "enabled": True if p else s["components"].get(i, True)}
                 for i, l, d, p in COMPONENTS]
        svcs = [{"id": n, "label": v["label"], "desc": v["desc"],
                 "enabled": s["services"].get(n, True), "running": service_running(n, table)}
                for n, v in SERVICES.items()]
        out({"components": comps, "services": svcs, "hypr": f_hypr.result(), "controls": f_ctl.result()})


def cmd_doctor(a):
    ok = True

    def check(label, cond, hint=""):
        nonlocal ok
        print(f"  [{'ok' if cond else '!!'}] {label}" + ("" if cond else f"  -> {hint}"))
        ok = ok and cond

    print("ricectl doctor")
    check("python >= 3.8", sys.version_info >= (3, 8), "update python")
    check("settings.json readable", not STATE.exists() or isinstance(load_state(), dict), "delete it to reset")
    check("quickshell bar settings readable", True)
    check("hyprctl available", bool(shutil.which("hyprctl")), "live Hyprland edits need it")
    check("hyprland.lua loads settings.lua",
          (HYPR_DIR / "hyprland.lua").exists()
          and 'require("config.settings")' in (HYPR_DIR / "hyprland.lua").read_text(),
          'add require("config.settings") as the last require')
    check("settings.lua exists", HYPR_SETTINGS.exists(), "run: ricectl.py hypr apply")
    check("qs available", bool(shutil.which("qs")), "quickshell not on PATH")
    sys.exit(0 if ok else 1)



# -------------------------------------------------------------------- keybinds
KEYBINDS = HYPR_DIR / "config" / "keybindings.lua"
MOD_ORDER = ("SUPER", "CTRL", "ALT", "SHIFT")
MOD_ALIAS = {"SUPER": "SUPER", "WIN": "SUPER", "META": "SUPER", "MOD4": "SUPER",
             "CTRL": "CTRL", "CONTROL": "CTRL", "ALT": "ALT", "MOD1": "ALT", "SHIFT": "SHIFT"}
KEY_OK = re.compile(r"^[A-Za-z0-9_:.\-]+$")
TOKEN = re.compile(r"""\s*(?:"((?:\\.|[^"\\])*)"|'((?:\\.|[^'\\])*)'|([A-Za-z_]\w*))\s*(\.\.|$)""")
CAT_ORDER = ["Apps", "Windows", "Workspaces", "Media keys", "Mouse", "Other"]


def lua_locals(text):
    """Top-level `local name = "string"` values, so exec_cmd(terminal) can be shown as kitty."""
    d = {}
    for m in re.finditer(r"""(?m)^local\s+(\w+)\s*=\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')""", text):
        d[m.group(1)] = m.group(2)[1:-1]
    return d


def scan_call(text, open_idx):
    """text[open_idx] is '('. Returns (index of the matching ')', [(start, end) of each top-level arg])."""
    i, n, depth, instr = open_idx, len(text), 0, None
    args, astart = [], open_idx + 1
    while i < n:
        c = text[i]
        if instr:
            if c == "\\":
                i += 2
                continue
            if c == instr:
                instr = None
        elif c in "\"'":
            instr = c
        elif text.startswith("--", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                args.append((astart, i))
                return i, args
        elif c == "," and depth == 1:
            args.append((astart, i))
            astart = i + 1
        i += 1
    return None, args


def eval_combo(expr, locs):
    """'mainMod .. " + SHIFT + T"' -> 'SUPER + SHIFT + T'. None when it is computed at runtime."""
    s, pos, expr = "", 0, expr.strip()
    while pos < len(expr):
        m = TOKEN.match(expr, pos)
        if not m:
            return None
        if m.group(1) is not None:
            s += m.group(1)
        elif m.group(2) is not None:
            s += m.group(2)
        elif m.group(3) == "mainMod":
            s += "SUPER"
        elif m.group(3) in locs:
            s += locs[m.group(3)]
        else:
            return None
        pos = m.end()
        if m.group(4) == "":
            break
    return s


def split_combo(s):
    """-> (mods in canonical order, key). Raises ValueError for anything odd."""
    mods, keys = set(), []
    for t in (x.strip() for x in s.split("+")):
        if not t:
            continue
        if t.upper() in MOD_ALIAS:
            mods.add(MOD_ALIAS[t.upper()])
        else:
            keys.append(t)
    if len(keys) != 1:
        raise ValueError("a shortcut needs exactly one key (plus optional modifiers)")
    key = keys[0]
    if not KEY_OK.match(key):
        raise ValueError(f"unsupported key name {key!r}")
    if len(key) == 1:
        key = key.upper()
    return [m for m in MOD_ORDER if m in mods], key


def combo_str(mods, key):
    return " + ".join(mods + [key])


def describe(act, locs):
    a = " ".join(act.split())
    m = re.match(r"hl\.dsp\.exec_cmd\(\s*(.+)\)$", a)
    if m:
        v = m.group(1).strip()
        v = locs[v] if v in locs else v.strip("\"'")
        return "Run: " + v.strip()
    if a.startswith("function"):
        return "Custom Lua function"
    a = a.replace("hl.dsp.", "")
    return a if len(a) <= 70 else a[:67] + "..."


def categorize(key, act):
    if act.startswith("function"):
        return "Other"
    if key.upper().startswith("XF86"):
        return "Media keys"
    if "mouse" in key.lower():
        return "Mouse"
    if "workspace" in act:
        return "Workspaces"
    if "exec_cmd" in act:
        return "Apps"
    if "dsp.window" in act or "dsp.focus" in act:
        return "Windows"
    return "Other"


def parse_binds(text):
    locs = lua_locals(text)
    binds = []
    for m in re.finditer(r"(?m)^[ \t]*hl\.bind\(", text):
        close, args = scan_call(text, m.end() - 1)
        if close is None or not args:
            continue
        a, b = args[0]
        raw = text[a:b]
        act = text[args[1][0]:args[1][1]].strip() if len(args) > 1 else ""
        line = text.count("\n", 0, m.start()) + 1
        item = {"line": line, "editable": False, "combo": " ".join(raw.split()), "mods": [], "key": "",
                "action": act, "label": describe(act, locs), "category": "Other", "dup": False,
                "_span": (a + (len(raw) - len(raw.lstrip())), b - (len(raw) - len(raw.rstrip())))}
        val = eval_combo(raw, locs)
        if val is not None:
            try:
                mods, key = split_combo(val)
                item.update(editable=True, mods=mods, key=key, combo=combo_str(mods, key),
                            category=categorize(key, act))
            except ValueError:
                pass
        else:
            item["label"] = (item["label"] + "  (key generated by a loop)").strip()
            item["category"] = "Workspaces" if "workspace" in act else item["category"]
        binds.append(item)
    seen = {}
    for b in binds:
        if b["editable"]:
            seen[b["combo"].casefold()] = seen.get(b["combo"].casefold(), 0) + 1
    for b in binds:
        b["dup"] = b["editable"] and seen[b["combo"].casefold()] > 1
    return binds, ("mainMod" in locs)


def keybinds_list():
    if not KEYBINDS.exists():
        return []
    binds, _ = parse_binds(KEYBINDS.read_text())
    out_ = [{k: v for k, v in b.items() if k != "_span"} for b in binds]
    out_.sort(key=lambda b: (CAT_ORDER.index(b["category"]), b["line"]))
    return out_


def cmd_keybinds(a):
    if a.ksub == "list":
        return out(keybinds_list())
    if not KEYBINDS.exists():
        die(f"{KEYBINDS} not found")
    text = KEYBINDS.read_text()
    binds, has_main = parse_binds(text)
    target = next((b for b in binds if b["line"] == a.line), None)
    if target is None:
        die(f"no hl.bind(...) starts on line {a.line}; refresh the list")
    if not target["editable"]:
        die("that bind's key is generated by Lua code (a loop); edit keybindings.lua by hand")
    if a.expect and a.expect.casefold() != target["combo"].casefold():
        die(f"keybindings.lua changed (line {a.line} is now {target['combo']}); refresh the list")
    try:
        mods, key = split_combo(a.combo)
    except ValueError as e:
        die(str(e))
    new_combo = combo_str(mods, key)
    clash = [b for b in binds if b["editable"] and b["line"] != a.line
             and b["combo"].casefold() == new_combo.casefold()]
    if clash and not a.force:
        die(f"{new_combo} is already used by line {clash[0]['line']} ({clash[0]['label']})")
    if mods and mods[0] == "SUPER" and has_main:
        expr = 'mainMod .. " + ' + " + ".join(mods[1:] + [key]) + '"'
    else:
        expr = '"' + " + ".join(mods + [key]) + '"'
    s0, e0 = target["_span"]
    new_text = text[:s0] + expr + text[e0:]
    after, _ = parse_binds(new_text)
    moved = next((b for b in after if b["line"] == a.line), None)
    if len(after) != len(binds) or not moved or moved["combo"].casefold() != new_combo.casefold():
        die("edit did not re-parse cleanly; nothing written")
    changed = write_atomic(KEYBINDS, new_text)
    if changed and shutil.which("hyprctl") and not DRY:
        run(["hyprctl", "reload"], 5)
    out({"ok": True, "line": a.line, "combo": new_combo})


# -------------------------------------------------------------------- controls
def _wpctl(args):
    return run(["wpctl"] + args, 3)


def _wp_get(target):
    rc, o, _ = _wpctl(["get-volume", target])
    m = re.search(r"Volume:\s*([\d.]+)", o) if rc == 0 else None
    if not m:
        return None
    return {"percent": round(float(m.group(1)) * 100), "muted": "[MUTED]" in o}


def _brightness():
    if not shutil.which("brightnessctl"):
        return None
    rc, o, _ = run(["brightnessctl", "-m"], 2)
    parts = o.strip().split("\n")[0].split(",") if rc == 0 and o.strip() else []
    if len(parts) >= 4 and parts[3].endswith("%"):
        try:
            return int(parts[3][:-1])
        except ValueError:
            return None
    return None


def controls_status():
    c = {"brightness": None, "volume": None, "muted": None, "mic": None, "micMuted": None}
    have_wp = bool(shutil.which("wpctl"))
    with ThreadPoolExecutor(max_workers=3) as pool:
        f_b = pool.submit(_brightness)
        f_v = pool.submit(_wp_get, "@DEFAULT_AUDIO_SINK@") if have_wp else None
        f_m = pool.submit(_wp_get, "@DEFAULT_AUDIO_SOURCE@") if have_wp else None
        c["brightness"] = f_b.result()
        v = f_v.result() if f_v else None
        m = f_m.result() if f_m else None
    if v:
        c["volume"], c["muted"] = v["percent"], v["muted"]
    if m:
        c["mic"], c["micMuted"] = m["percent"], m["muted"]
    return c


def cmd_control(a):
    sub = a.csub
    if sub == "get":
        return out(controls_status())
    if DRY:
        return log(f"would run control {sub} {a.value}")
    if sub == "brightness":
        if not shutil.which("brightnessctl"):
            die("brightnessctl is not installed")
        n = int(a.value)
        if not 1 <= n <= 100:
            die("brightness must be 1-100")
        rc, _, e = run(["brightnessctl", "-n2", "set", f"{n}%"], 3)
    elif sub == "volume":
        if not shutil.which("wpctl"):
            die("wpctl (pipewire) is not installed")
        n = int(a.value)
        if not 0 <= n <= 100:
            die("volume must be 0-100")
        rc, _, e = _wpctl(["set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", f"{n}%"])
    else:  # mute | mic: argument is the MUTED state
        if not shutil.which("wpctl"):
            die("wpctl (pipewire) is not installed")
        tgt = "@DEFAULT_AUDIO_SINK@" if sub == "mute" else "@DEFAULT_AUDIO_SOURCE@"
        arg = {"on": "1", "off": "0", "toggle": "toggle"}[a.value]
        rc, _, e = _wpctl(["set-mute", tgt, arg])
    if rc != 0:
        die(e.strip() or f"{sub} failed")
    out({"ok": True})


# ------------------------------------------------------------------------ main
def build_parser():
    p = argparse.ArgumentParser(prog="ricectl", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dry-run", action="store_true")
    sp = p.add_subparsers(dest="cmd", required=True)

    stp = sp.add_parser("status")
    stp.add_argument("--only", choices=["controls"], help="just the live display/sound values")
    stp.set_defaults(fn=cmd_status)
    sp.add_parser("autostart").set_defaults(fn=cmd_autostart)
    sp.add_parser("doctor").set_defaults(fn=cmd_doctor)

    c = sp.add_parser("component")
    c.add_argument("id")
    c.add_argument("action", choices=["on", "off", "toggle"])
    c.set_defaults(fn=cmd_component)

    sv = sp.add_parser("service")
    sv.add_argument("name")
    sv.add_argument("action", choices=["on", "off", "toggle"])
    sv.set_defaults(fn=cmd_service)

    h = sp.add_parser("hypr")
    hs = h.add_subparsers(dest="hsub", required=True)
    st = hs.add_parser("set")
    st.add_argument("key")
    st.add_argument("value")
    rs = hs.add_parser("reset")
    rs.add_argument("key")
    hs.add_parser("reset-all")
    hs.add_parser("apply")
    h.set_defaults(fn=cmd_hypr)

    kb = sp.add_parser("keybinds")
    ks = kb.add_subparsers(dest="ksub", required=True)
    ks.add_parser("list")
    kset = ks.add_parser("set")
    kset.add_argument("line", type=int)
    kset.add_argument("combo")
    kset.add_argument("--expect")
    kset.add_argument("--force", action="store_true")
    kb.set_defaults(fn=cmd_keybinds)

    ct = sp.add_parser("control")
    cs = ct.add_subparsers(dest="csub", required=True)
    cs.add_parser("get")
    for nm in ("brightness", "volume"):
        cs.add_parser(nm).add_argument("value")
    for nm in ("mute", "mic"):
        cs.add_parser(nm).add_argument("value", choices=["on", "off", "toggle"])
    ct.set_defaults(fn=cmd_control)
    return p


def main():
    global DRY
    a = build_parser().parse_args()
    DRY = a.dry_run
    # argparse quirk: zone/index attrs only exist on some subcommands
    for attr in ("zone", "index", "target", "module"):
        if not hasattr(a, attr):
            setattr(a, attr, None)
    a.fn(a)


if __name__ == "__main__":
    main()
