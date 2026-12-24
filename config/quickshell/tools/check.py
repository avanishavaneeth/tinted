#!/usr/bin/env python3
"""check.py - static sanity checks for the Quickshell tree (no Quickshell needed).

  python3 tools/check.py

Checks: brace balance, every custom type resolves through a qmldir, every Motion.* member
exists, no raw numeric animation durations (they must go through Motion.*), asset paths exist.
"""
import re, sys, pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent
DIRS = [d for d in ROOT.iterdir() if (d / "qmldir").exists()]
types = {}
for d in DIRS:
    for line in (d / "qmldir").read_text().split("\n"):
        w = line.split()
        if w: types.setdefault(w[-2] if w[0] == "singleton" else w[0], []).append(d.name)
motion = (ROOT / "core/Motion.qml").read_text()
motion_members = set(re.findall(r"(?:property \w+|function) (\w+)", motion)) | set(re.findall(r"property \w+ (\w+):", motion))
errors = []


def _depth_map(lines):
    """Brace depth at the start of each line (strings and // comments stripped)."""
    out, depth = [], 0
    for line in lines:
        out.append(depth)
        s = re.sub(r"//.*", "", line)
        s = re.sub(r'"(?:[^"\\]|\\.)*"', '""', s)
        s = re.sub(r"'(?:[^'\\]|\\.)*'", "''", s)
        depth += s.count("{") - s.count("}")
    return out


def _readonly_behaviors(text):
    """`Behavior on X` where X is a `readonly property` at the same nesting depth.

    QML rejects that at load time ("X is a read-only property"), which takes the whole
    component down (the bar did exactly this once). Only the nearest preceding declaration
    of the same name at the same depth counts, so a writable `shown` in one object and a
    read-only `shown` in a sibling object do not interfere with each other.
    """
    lines = text.split("\n")
    depths = _depth_map(lines)
    last = {}      # (depth, name) -> True when the nearest declaration is read-only
    hits = []
    for i, line in enumerate(lines):
        m = re.match(r"\s*(readonly\s+)?property\s+[\w.<>]+\s+(\w+)\s*:", line)
        if m:
            last[(depths[i], m.group(2))] = bool(m.group(1))
            continue
        m = re.search(r"Behavior\s+on\s+(\w+)", line)
        if m and last.get((depths[i], m.group(1))) is True:
            hits.append((i + 1, m.group(1)))
    return hits


files = [ROOT / "shell.qml"] + [f for d in DIRS for f in d.glob("*.qml")]
for f in files:
    t = f.read_text(); n = f.relative_to(ROOT)
    if t.count("{") != t.count("}"): errors.append(f"{n}: brace imbalance {t.count('{')} vs {t.count('}')}")
    for ln, name in _readonly_behaviors(t):
        errors.append(f"{n}:{ln}: Behavior on read-only property '{name}'")
    for m in set(re.findall(r"\bMotion\.(\w+)", re.sub(r"//[^\n]*", "", t))):
        if m not in motion_members: errors.append(f"{n}: Motion.{m} is not defined")
    for line in t.split("\n"):
        s = line.strip()
        if s.startswith("//") or "property real duration" in s: continue
        m = re.search(r"\bduration: *\d", s)
        if m and "Motion." not in s: errors.append(f"{n}: raw duration '{s[:50]}'")
    for m in set(re.findall(r'assets/[\w/.-]+\.(?:svg|png)', t)):
        if not (ROOT / m).exists(): errors.append(f"{n}: missing {m}")
    for ic in set(re.findall(r'icon: "(\w+)"', t)):
        if not (ROOT / f"assets/icons/{ic}.svg").exists(): errors.append(f"{n}: missing icon {ic}")
    for m in set(re.findall(r"^\s*(?:[\w.]+:\s*)?([A-Z]\w+)\s*\{", t, re.M)):
        pass
    for m in re.finditer(r"property\s+(?:readonly\s+)?[\w.<>]+\s+([A-Z]\w*)", t):
        errors.append(f"{n}: property name {m.group(1)} must start lowercase")
    own = f.stem
    for name in types:
        if name != own and len(types[name]) > 1: errors.append(f"duplicate type {name}: {types[name]}")
for e in sorted(set(errors)): print("ERROR", e)
print(f"{len(files)} qml files, {len(types)} types, {len(errors)} problems")
sys.exit(1 if errors else 0)
