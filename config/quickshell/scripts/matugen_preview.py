#!/usr/bin/env python3
"""Colours each Matugen style would give the current wallpaper. Writes nothing (--dry-run)."""
import json, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

STYLES = ["vibrant", "expressive", "fruit-salad", "tonal-spot", "fidelity",
          "content", "rainbow", "neutral", "monochrome"]
ROLES = ["primary", "secondary", "tertiary", "surface_container_high"]

def hex_of(node):
    if isinstance(node, str):
        return node if node.startswith("#") else None
    if isinstance(node, dict):
        return hex_of(node.get("color") or node.get("hex"))
    return None

def pick(colors, role):
    """Matugen versions differ: colors[role][mode] or colors[mode][role]."""
    for mode in ("dark", "default"):
        for a, b in ((role, mode), (mode, role)):
            found = hex_of((colors.get(a) or {}).get(b))
            if found:
                return found
    return None

def preview(style, image):
    base = ["matugen", "image", image, "-t", "scheme-" + style, "-m", "dark", "--json", "hex", "--dry-run"]
    for extra in (["--source-color-index", "0"], []):     # older Matugen lacks the flag
        r = subprocess.run(base + extra, capture_output=True, text=True, timeout=40,
                           stdin=subprocess.DEVNULL)
        if r.returncode == 0:
            colors = json.loads(r.stdout[r.stdout.index("{"):])["colors"]
            return [c for c in (pick(colors, role) for role in ROLES) if c]
    raise RuntimeError((r.stderr or "matugen failed").strip().splitlines()[-1])

def main():
    try:
        image = (Path.home() / ".local/state/hypr-wallpaper/current").read_text().strip()
        with ThreadPoolExecutor(max_workers=3) as pool:
            done = pool.map(lambda s: preview(s, image), STYLES)
            print(json.dumps({"styles": dict(zip(STYLES, done))}))
    except Exception as e:
        print(json.dumps({"styles": {}, "error": str(e)}))

if __name__ == "__main__":
    main()
