#!/usr/bin/env python3
"""cliphist / screenshot-folder backend for ClipboardPanel.qml.

Commands:
  list            clipboard history (images are decoded to a thumbnail cache)
  shots           files in ~/Pictures/Screenshots, newest first
  copy <id>       put a history entry back on the clipboard
  delete <id>     remove a history entry
  wipe            clear the whole history
"""
from __future__ import annotations
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

HOME = os.path.expanduser("~")
CACHE = os.path.join(HOME, ".cache", "quickshell-clip")
SHOTS = os.path.join(HOME, "Pictures", "Screenshots")
IMG = re.compile(r"^\[\[ binary data .*?(png|jpe?g|bmp|gif|webp).*? \]\]", re.I)


def emit(value):
    print(json.dumps(value, ensure_ascii=False))


def sniff(data: bytes):
    if data.startswith(b"\x89PNG"): return "image/png"
    if data.startswith(b"\xff\xd8"): return "image/jpeg"
    if data[:6] in (b"GIF87a", b"GIF89a"): return "image/gif"
    if data[:2] == b"BM" and len(data) > 26 and data[6:10] == b"\0\0\0\0": return "image/bmp"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP": return "image/webp"
    return None


def clip_list():
    p = subprocess.run(["cliphist", "list"], capture_output=True, timeout=10)
    if p.returncode:
        raise RuntimeError(p.stderr.decode(errors="replace").strip()
                           or "cliphist failed (is it installed?)")
    os.makedirs(CACHE, exist_ok=True)
    rows, keep, missing = [], set(), []
    for raw in p.stdout.decode(errors="replace").splitlines()[:150]:
        if "\t" not in raw:
            continue
        cid, preview = raw.split("\t", 1)
        if not cid.isdigit():
            continue
        m = IMG.match(preview)
        path = None
        if m:
            ext = m.group(1).lower().replace("jpeg", "jpg")
            path = os.path.join(CACHE, f"{cid}.{ext}")
            keep.add(path)
            if not os.path.exists(path) and len(missing) < 40:
                missing.append((cid, path))
        rows.append((cid, preview, path))

    def decode_one(job):
        cid, path = job
        d = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=10)
        if d.returncode == 0 and d.stdout:
            with open(path, "wb") as f:
                f.write(d.stdout)

    if missing:  # up to 40 new images: decode a few at a time instead of one by one
        with ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(decode_one, missing))

    items = []
    for cid, preview, path in rows:
        if path and os.path.exists(path):
            label = preview.strip("[] ").replace("binary data ", "Image · ")
            items.append({"id": cid, "kind": "image", "text": label, "path": path})
        else:
            items.append({"id": cid, "kind": "text", "text": preview})
    for name in os.listdir(CACHE):
        full = os.path.join(CACHE, name)
        if full not in keep:
            try:
                os.unlink(full)
            except OSError:
                pass
    emit({"ok": True, "items": items})


def shots():
    exts = (".png", ".jpg", ".jpeg", ".webp")
    files = []
    if os.path.isdir(SHOTS):
        for e in os.scandir(SHOTS):
            if e.is_file() and e.name.lower().endswith(exts):
                files.append((e.stat().st_mtime, e.name, e.path))
    files.sort(reverse=True)
    items = [{"id": path, "kind": "image", "name": name, "path": path,
              "date": time.strftime("%b %d, %H:%M", time.localtime(mt))}
             for mt, name, path in files[:80]]
    emit({"ok": True, "items": items})


def copy(cid):
    d = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=10)
    if d.returncode:
        raise RuntimeError("Could not read that entry")
    cmd = ["wl-copy"]
    mime = sniff(d.stdout)
    if mime:
        cmd += ["--type", mime]
    w = subprocess.run(cmd, input=d.stdout, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=10)
    if w.returncode:
        raise RuntimeError("wl-copy failed")
    emit({"ok": True})


def delete(cid):
    subprocess.run(["cliphist", "delete"], input=f"{cid}\t\n".encode(),
                   capture_output=True, timeout=10)
    emit({"ok": True})


def main():
    if len(sys.argv) < 2:
        raise RuntimeError("Missing command")
    cmd = sys.argv[1]
    if cmd == "list": clip_list()
    elif cmd == "shots": shots()
    elif cmd == "copy" and len(sys.argv) == 3: copy(sys.argv[2])
    elif cmd == "delete" and len(sys.argv) == 3: delete(sys.argv[2])
    elif cmd == "wipe":
        subprocess.run(["cliphist", "wipe"], capture_output=True, timeout=10)
        emit({"ok": True})
    else:
        raise RuntimeError("Unknown command")


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError as exc:
        emit({"ok": False, "error": f"{exc.filename or 'required tool'} is not installed"})
        sys.exit(1)
    except Exception as exc:
        emit({"ok": False, "error": str(exc)})
        sys.exit(1)
