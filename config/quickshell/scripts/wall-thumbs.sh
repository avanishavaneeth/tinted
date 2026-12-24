#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="$HOME/Pictures/wallpapers"
CACHE_DIR="$HOME/.cache/wallpaper-thumbs"

mkdir -p "$CACHE_DIR"
rm -f "$CACHE_DIR"/.*.tmp.jpg

shopt -s nullglob
declare -A expected=()

found=0
generated=0
skipped=0

while IFS= read -r -d '' src; do
    found=$((found + 1))

    name="$(basename "$src").jpg"
    out="$CACHE_DIR/$name"
    tmp="$CACHE_DIR/.${name}.tmp.jpg"

    expected["$name"]=1

    # Reuse existing thumbnails if the original hasn't changed.
    if [[ -f "$out" && "$out" -nt "$src" ]]; then
        skipped=$((skipped + 1))
        continue
    fi

    ext="${src##*.}"
    ext="${ext,,}"

    case "$ext" in
        mp4|webm)
            ffmpeg -y -loglevel error \
                -i "$src" \
                -frames:v 1 \
                -vf "scale=500:500:force_original_aspect_ratio=decrease" \
                -q:v 3 "$tmp" || {
                    rm -f "$tmp"
                    echo "Failed: $src" >&2
                    continue
                }
            ;;
        *)
            magick "${src}[0]" \
                -auto-orient \
                -thumbnail '500x500>' \
                -background '#202020' \
                -alpha remove \
                -alpha off \
                -strip \
                -quality 82 \
                "$tmp" || {
                    rm -f "$tmp"
                    echo "Failed: $src" >&2
                    continue
                }
            ;;
    esac

    mv -f "$tmp" "$out"
    generated=$((generated + 1))

done < <(
    find "$SRC_DIR" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' \
        -o -iname '*.png' -o -iname '*.webp' \
        -o -iname '*.gif' -o -iname '*.mp4' \
        -o -iname '*.webm' \) -print0 | sort -z
)

# Remove thumbnails whose original files no longer exist.
if (( found > 0 )); then
    for thumb in "$CACHE_DIR"/*.jpg; do
        name="$(basename "$thumb")"
        if [[ ! ${expected[$name]+exists} ]]; then
            rm -f "$thumb"
        fi
    done
fi

# Theme colours for the picker's colour line: dark / accent / light of every
# thumbnail, written to colors.json (only new or changed thumbnails are read).
python3 - "$CACHE_DIR" <<'PY' || echo "Failed: colors.json" >&2
import colorsys, json, os, re, subprocess, sys
d = sys.argv[1]
path = os.path.join(d, "colors.json")
try:
    old = json.load(open(path))
except Exception:
    old = {}
thumbs = sorted(f for f in os.listdir(d) if f.endswith(".jpg") and not f.startswith("."))
line_re = re.compile(r"^\s*(\d+):.*?(#[0-9A-Fa-f]{6})")

def pick(hist):
    tot = sum(n for n, _ in hist) or 1
    cl = []
    for n, h in hist:
        r, g, b = (int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
        _, l, s = colorsys.rgb_to_hls(r, g, b)
        _, _, v = colorsys.rgb_to_hsv(r, g, b)
        sv = colorsys.rgb_to_hsv(r, g, b)[1]
        cl.append(dict(h=h.lower(), share=n / tot, l=l, s=sv, v=v))
    main = [c for c in cl if c["share"] >= 0.03] or cl
    dark = min(main, key=lambda c: c["l"])
    light = max(main, key=lambda c: c["l"])
    rest = [c for c in cl if c is not dark and c is not light] or cl
    acc = max(rest, key=lambda c: c["s"] * (0.35 + c["v"]) * (c["share"] ** 0.5))
    return [dark["h"], acc["h"], light["h"]]

out, n_new = {}, 0
for f in thumbs:
    fp = os.path.join(d, f)
    m = int(os.path.getmtime(fp))
    e = old.get(f)
    if e and e.get("m") == m and len(e.get("c", [])) == 3:
        out[f] = e
        continue
    try:
        r = subprocess.run(
            ["magick", fp, "-resize", "96x96", "-colors", "12", "-format", "%c", "histogram:info:-"],
            capture_output=True, text=True, timeout=30)
        hist = [(int(mm.group(1)), mm.group(2)) for mm in map(line_re.match, r.stdout.splitlines()) if mm]
        if hist:
            out[f] = {"m": m, "c": pick(hist)}
            n_new += 1
    except Exception:
        pass
tmp = path + ".tmp"
json.dump(out, open(tmp, "w"))
os.replace(tmp, path)
print(f"  Colours:   {len(out)} ({n_new} new)")
PY

echo "Wallpaper thumbnails:"
echo "  Found:     $found"
echo "  Generated: $generated"
echo "  Cached:    $skipped"
echo "  Location:  $CACHE_DIR"
