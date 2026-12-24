#!/usr/bin/env bash
# wallpaper-next.sh: set a wallpaper, then regenerate the theme from it.
#
#   wallpaper-next.sh                 next wallpaper in the folder
#   wallpaper-next.sh --prev          previous wallpaper
#   wallpaper-next.sh --random        a random one (never the current one)
#   wallpaper-next.sh /path/img.jpg   that wallpaper (what the picker calls)
#   wallpaper-next.sh /path/img.jpg '#rrggbb'
#                                     that wallpaper, but build the theme from
#                                     this colour (picker: 1/2/3)
#   wallpaper-next.sh /path/img.jpg '#rrggbb' dark|accent|light
#                                     also sets the theme mode: dark -> dark,
#                                     accent -> smart, light -> light
#
# Stills use xwww (a fork of awww with 30 transitions) when it is installed,
# and fall back to awww otherwise.
#
# Videos and GIFs get the same transitions. The transition plays into the first
# frame of the clip (a "poster"), then the clip starts on top of it. When a clip
# is replaced, its last frame is the starting point of the next transition.

set -euo pipefail

# Hyprland does not always put ~/.local/bin on PATH (xwww lives there)
export PATH="$HOME/.local/bin:$PATH"

# ───────────── Settings ─────────────
SRC_DIR="$HOME/Pictures/wallpapers"
STATE_DIR="$HOME/.local/state/hypr-wallpaper"
CACHE_DIR="$HOME/.cache/hypr-wallpaper"
MATUGEN_SCHEME="scheme-vibrant"
MATUGEN_MODE="smart"
# When a colour is picked in the picker (keys 1/2/3 or a click) the theme MODE
# follows the pick:
#   1  dark   -> MODE_DARK   (dark theme, deep and rich)
#   2  accent -> MODE_ACCENT (smart, as for an automatic change)
#   3  light  -> MODE_LIGHT  (light theme, soft pastel)
MODE_DARK="dark"
MODE_ACCENT="$MATUGEN_MODE"
MODE_LIGHT="light"
# Matugen takes its tint from how colourful the seed is, and a near-black or
# near-white colour has almost none, so the theme would come out grey. For the
# dark and light picks the hue is kept and the seed gets enough colour strength.
SEED_GREY_BELOW="0.015"       # saturation (0-1): under this there is no hue to keep
SEED_DARK_SAT="0.60"          # colour strength given to the dark pick
SEED_LIGHT_SAT="0.35"         # colour strength given to the light pick

# Wallpaper setter: "auto" (xwww if installed, else awww), "xwww" or "awww"
WP_BACKEND="auto"

# Transition lists (the picked backend decides which one is used)
TRANSITIONS_XWWW=(
    outer center top bottom left right wipe wave grow any fade
    dissolve zoom pixelate blinds spiral static parallax parallax-left parallax-right parallax-invert melt shatter
    ink paint contagion 
)
TRANSITIONS_AWWW=(outer center top bottom left right wipe wave grow any fade)

# "cycle" goes through the list in order, "random" picks one each time
TRANSITION_MODE="cycle"
TRANSITION_FPS=60
TRANSITION_DURATION=1.5

# Optional settings written by the Quickshell settings UI (transition.json).
TRANSITION_SETTINGS="$STATE_DIR/transition.json"
if [[ -s "$TRANSITION_SETTINGS" ]]; then
    _tvals=$(python3 - "$TRANSITION_SETTINGS" <<'PYJSON'
import json,sys
try:
    d=json.load(open(sys.argv[1]))
except Exception:
    raise SystemExit
mode=str(d.get('mode','')).strip().lower()
if mode in ('cycle','random'): print('MODE='+mode)
try:
    fps=int(d.get('fps',0))
    if 1<=fps<=240: print('FPS='+str(fps))
except Exception: pass
try:
    dur=float(d.get('duration',0))
    if 0.1<=dur<=10: print('DUR='+str(dur))
except Exception: pass
tt=str(d.get('type','')).strip().lower()
if tt: print('TYPE='+tt)
PYJSON
)
    while IFS= read -r line; do
        case "$line" in
            MODE=*) TRANSITION_MODE="${line#MODE=}" ;;
            FPS=*) TRANSITION_FPS="${line#FPS=}" ;;
            DUR=*) TRANSITION_DURATION="${line#DUR=}" ;;
            TYPE=*) TRANSITION_TYPE_OVERRIDE="${line#TYPE=}" ;;
        esac
    done <<< "$_tvals"
fi
TRANSITION_TYPE_OVERRIDE="${TRANSITION_TYPE_OVERRIDE:-}" 

# Video wallpapers (mpvpaper). panscan=1.0 fills the screen the same way the
# still setter does, so the first frame of the clip lines up with the poster.
MPV_OPTS="no-audio loop-file=inf panscan=1.0"

# Easing curves, one picked at random per change
BEZIERS=(".42,0,.58,1" ".43,1.19,1,.4" ".25,.1,.25,1" ".7,0,.3,1")

# Still copy of the current wallpaper for other widgets. Set to "" to turn it off.
WALL_LINK="$HOME/.cache/wallpaper-current"

TRANS_FILE="$STATE_DIR/transition"
CURRENT_FILE="$STATE_DIR/current"
MPV_PID_FILE="$STATE_DIR/mpvpaper.pid"
LOCK_FILE="$STATE_DIR/lock"
MPV_SOCK="$STATE_DIR/mpv.sock"

# Colour style picked in the shell settings (Bar page): one of the matugen scheme types.
# Anything unknown is ignored, so a bad file can never break a wallpaper change.
SCHEME_FILE="$STATE_DIR/scheme"
if [[ -s "$SCHEME_FILE" ]]; then
    picked=$(<"$SCHEME_FILE")
    case "$picked" in
        scheme-vibrant|scheme-expressive|scheme-fruit-salad|scheme-tonal-spot|scheme-fidelity|scheme-content|scheme-rainbow|scheme-neutral|scheme-monochrome)
            MATUGEN_SCHEME="$picked" ;;
    esac
fi

# Optional explicit path to your spicetify refresh script
SPICETIFY_SCRIPT="$HOME/.config/matugen/scripts/spicetify-refresh.sh"

# ───────────── Helpers ─────────────
USER=${USER:-$(id -un)}
have() { command -v "$1" >/dev/null 2>&1; }
warn() { echo "warning: $*" >&2; }
die() {
    echo "error: $*" >&2
    have notify-send && notify-send -u low -i dialog-error "Wallpaper" "$*" || true
    exit 1
}

read_counter() {
    local v=0
    [[ -f "$1" ]] && v=$(<"$1")
    [[ "$v" =~ ^[0-9]+$ ]] || v=0
    echo "$v"
}

# ───────────── Pick the wallpaper setter ─────────────
WP=""
WP_DAEMON=""
OTHER_DAEMON=""
TRANSITIONS=()

pick_backend() {
    case "$WP_BACKEND" in
        xwww) have xwww || die "xwww is not installed" ; WP=xwww ;;
        awww) have awww || die "awww is not installed" ; WP=awww ;;
        auto)
            if   have xwww; then WP=xwww
            elif have awww; then WP=awww
            else die "neither xwww nor awww is installed"
            fi
            ;;
        *) die "WP_BACKEND must be auto, xwww or awww" ;;
    esac

    if [[ "$WP" == xwww ]]; then
        WP_DAEMON=xwww-daemon
        OTHER_DAEMON=awww-daemon
        TRANSITIONS=("${TRANSITIONS_XWWW[@]}")
    else
        WP_DAEMON=awww-daemon
        OTHER_DAEMON=xwww-daemon
        TRANSITIONS=("${TRANSITIONS_AWWW[@]}")
    fi
}

mkdir -p "$STATE_DIR" "$CACHE_DIR"

# ───────────── Locking ─────────────
LOCK_PID="$LOCK_FILE.pid"
for _ in {1..50}; do
    if ( set -o noclobber; echo $$ > "$LOCK_PID" ) 2>/dev/null; then break; fi
    holder=$(cat "$LOCK_PID" 2>/dev/null || true)
    if [[ ! "$holder" =~ ^[0-9]+$ ]] || ! kill -0 "$holder" 2>/dev/null; then
        rm -f "$LOCK_PID"
        continue
    fi
    sleep 0.2
done
[[ "$(cat "$LOCK_PID" 2>/dev/null || true)" == "$$" ]] \
    || die "another wallpaper change is still running"
trap 'rm -f "$LOCK_PID"' EXIT

have matugen || die "matugen is not installed"

# ───────────── Choose the wallpaper ─────────────
WALLS=()
list_wallpapers() {
    [[ -d "$SRC_DIR" ]] || die "wallpaper folder not found: $SRC_DIR"
    mapfile -d '' WALLS < <(
        find "$SRC_DIR" -maxdepth 1 -type f \
            \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
            -o -iname '*.webp' -o -iname '*.gif' \
            -o -iname '*.mp4' -o -iname '*.webm' \) -print0 \
            | sort -z | xargs -0 -r realpath -z --
    )
    (( ${#WALLS[@]} > 0 )) || die "no supported wallpapers in $SRC_DIR"
}

current_index() {
    local cur="" i
    [[ -f "$CURRENT_FILE" ]] && cur=$(<"$CURRENT_FILE")
    for i in "${!WALLS[@]}"; do
        if [[ "${WALLS[i]}" == "$cur" ]]; then
            echo "$i"
            return
        fi
    done
    echo -1
}

choose_wallpaper() {
    local arg=${1:-} n idx
    case "$arg" in
        ""|--next|--prev|--random)
            list_wallpapers
            n=${#WALLS[@]}
            idx=$(current_index)
            case "$arg" in
                --prev)   (( idx < 0 )) && idx=0 ; echo "${WALLS[(idx - 1 + n) % n]}" ;;
                --random)
                    if (( n == 1 )); then echo "${WALLS[0]}"; return; fi
                    local pick=$idx
                    while (( pick == idx )); do pick=$(( RANDOM % n )); done
                    echo "${WALLS[pick]}"
                    ;;
                *)        echo "${WALLS[(idx + 1) % n]}" ;;
            esac
            ;;
        -*) die "unknown option: $arg" ;;
        *)
            [[ -f "$arg" ]] || die "wallpaper not found: $arg"
            realpath -- "$arg"
            ;;
    esac
}

# ───────────── Stop dynamic wallpaper ─────────────
stop_dynamic() {
    local old=""
    [[ -f "$MPV_PID_FILE" ]] && old=$(<"$MPV_PID_FILE")
    [[ "$old" =~ ^[0-9]+$ ]] && kill "$old" 2>/dev/null || true
    pkill -u "$USER" '^\.?mpvpaper(-w[a-z]*)?$' 2>/dev/null || true
    rm -f "$MPV_PID_FILE" "$MPV_SOCK"
}

video_running() {
    local pid=""
    [[ -f "$MPV_PID_FILE" ]] && pid=$(<"$MPV_PID_FILE")
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

# Freeze the playing video and save the exact frame on screen. Prints the file
# path. Fails quietly (the caller falls back to the poster) if no video is
# playing, socat is missing or mpv does not answer.
handoff_frame() {
    video_running && have socat && [[ -S "$MPV_SOCK" ]] || return 1
    local out="$CACHE_DIR/handoff-$$.png" reply
    rm -f "$CACHE_DIR"/handoff-*.png
    reply=$(printf '%s\n%s\n' \
        '{"command":["set_property","pause",true]}' \
        "{\"command\":[\"screenshot-to-file\",\"$out\",\"video\"]}" \
        | timeout 3 socat -t 0.6 - "UNIX-CONNECT:$MPV_SOCK" 2>/dev/null) || true
    (( $(grep -o '"error":"success"' <<<"$reply" | wc -l) >= 2 )) || return 1
    [[ -s "$out" ]] || return 1
    echo "$out"
}

# First frame of a clip, cached (rebuilt when the clip is newer)
make_poster() {
    local key poster
    key=$(printf '%s' "$1" | sha1sum | cut -c1-16)
    poster="$CACHE_DIR/poster-$key.png"
    if [[ ! -s "$poster" || "$1" -nt "$poster" ]]; then
        ffmpeg -y -loglevel error -i "$1" -frames:v 1 "$poster" || return 1
    fi
    echo "$poster"
}

# ───────────── Apply: Still (xwww / awww) ─────────────
ensure_daemon() {
    # A daemon left over from the other backend would draw its own layer,
    # so stop it first.
    pkill -u "$USER" "^\.?${OTHER_DAEMON}(-w[a-z]*)?$" 2>/dev/null || true

    "$WP" query >/dev/null 2>&1 && return

    "$WP_DAEMON" >/dev/null 2>&1 &
    disown
    for _ in {1..25}; do
        "$WP" query >/dev/null 2>&1 && return
        sleep 0.2
    done
    die "$WP_DAEMON did not start"
}

pick_transition() {
    local n
    # Optional fixed type from settings UI (xwww/awww transition name).
    if [[ -n "${TRANSITION_TYPE_OVERRIDE:-}" ]]; then
        echo "$TRANSITION_TYPE_OVERRIDE"
        return
    fi
    if [[ "$TRANSITION_MODE" == random ]]; then
        echo "${TRANSITIONS[RANDOM % ${#TRANSITIONS[@]}]}"
        return
    fi
    n=$(read_counter "$TRANS_FILE")
    echo $(( (n + 1) % ${#TRANSITIONS[@]} )) > "$TRANS_FILE"
    echo "${TRANSITIONS[n % ${#TRANSITIONS[@]}]}"
}

# Play one transition into an image (or set it instantly). Used for stills and
# for the poster of a video, so every kind of wallpaper gets the same effects.
transition_to() {
    local img=$1 mode=${2:-animated}
    ensure_daemon

    if [[ "$mode" == instant ]]; then
        "$WP" img "$img" --transition-type none
        return
    fi

    local transition
    transition=$(pick_transition)

    local args=(
        --transition-type "$transition"
        --transition-fps "$TRANSITION_FPS"
        --transition-duration "$TRANSITION_DURATION"
        --transition-bezier "${BEZIERS[RANDOM % ${#BEZIERS[@]}]}"
    )

    case "$transition" in
        wipe|wave)
            args+=(--transition-angle $(( (RANDOM % 8) * 45 )))
            ;;
        grow|outer|zoom|clock|ripple|spiral)
            args+=(--transition-pos "0.$(( RANDOM % 9 + 1 )),0.$(( RANDOM % 9 + 1 ))")
            ;;
        simple)
            # simple ignores duration; its default step (2) is very slow
            args+=(--transition-step 30)
            ;;
    esac

    local t0 t1 remain
    t0=$(date +%s.%N)
    "$WP" img "$img" "${args[@]}"
    t1=$(date +%s.%N)

    # Whatever is drawn on top next (the video) would hide the transition if it
    # were still running, so wait out whatever time is left of it.
    remain=$(awk -v a="$t0" -v b="$t1" -v d="$TRANSITION_DURATION" \
        'BEGIN { r = d + 0.15 - (b - a); printf "%.2f", (r > 0 ? r : 0) }')
    if [[ "$remain" != "0.00" ]]; then
        sleep "$remain"
    fi
}

set_static() {
    # If a video is playing, its exact last frame is put underneath it first.
    # Stopping the video then reveals that frame and the transition starts from it.
    local from=""
    from=$(handoff_frame || true)
    if [[ -n "$from" ]]; then
        transition_to "$from" instant
    fi
    stop_dynamic

    transition_to "$1"
}

# ───────────── Apply: Dynamic (mpvpaper) ─────────────
# $1 = the clip, $2 = its first frame. The transition runs into the first frame,
# then the clip starts on top of it. The first frame stays underneath the clip so
# the next change has something to transition from.
set_dynamic() {
    have mpvpaper || die "mpvpaper is not installed (needed for gif/mp4/webm)"

    local from=""
    from=$(handoff_frame || true)
    if [[ -n "$from" ]]; then
        transition_to "$from" instant
    fi
    stop_dynamic

    transition_to "$2"

    rm -f "$MPV_SOCK"
    nohup mpvpaper -o "$MPV_OPTS input-ipc-server=$MPV_SOCK" ALL "$1" \
        > "$CACHE_DIR/mpvpaper.log" 2>&1 </dev/null &
    local new=$!
    disown
    echo "$new" > "$MPV_PID_FILE"

    sleep 0.6
    kill -0 "$new" 2>/dev/null \
        || die "mpvpaper exited right away (see $CACHE_DIR/mpvpaper.log)"
}
# ───────────── Theme & Refresh ─────────────
reload_all() {
    # Everything reloads at the same moment, in parallel
    pkill -u "$USER" -USR1 '^\.?kitty(-w[a-z]*)?$' 2>/dev/null &
    pkill -u "$USER" -USR1 '^\.?cava(-w[a-z]*)?$' 2>/dev/null &
    pkill -u "$USER" -USR2 '^\.?btop(-w[a-z]*)?$' 2>/dev/null &
    [[ -x "$HOME/.config/hypr/Scripts/restart-swayosd.sh" ]] \
        && bash "$HOME/.config/hypr/Scripts/restart-swayosd.sh" >/dev/null 2>&1 &
    python3 "$HOME/.config/quickshell/scripts/themectl.py" \
        reload --force --replace-symlinks >/dev/null 2>&1 &
    wait || true

    # Hyprland last, once every color file is in place
    have hyprctl && hyprctl reload >/dev/null 2>&1 || true
}

run_matugen() {
    local img=$1 seed=${2:-} role=${3:-accent} done_seed=0

    # 1. write ALL color files first (no hooks, nothing reloads yet)
    #    A colour picked in the picker wins over the image's own colour.
    if [[ "$seed" =~ ^#[0-9a-fA-F]{6}$ ]]; then
        local stype=$MATUGEN_SCHEME useed=$seed smode=$MODE_ACCENT
        case "$role" in
            dark)  smode=$MODE_DARK ;;
            light) smode=$MODE_LIGHT ;;
            *)     smode=$MODE_ACCENT ;;
        esac
        read -r useed stype < <(python3 - "$seed" "$role" "$MATUGEN_SCHEME" "$SEED_GREY_BELOW" \
            "$SEED_DARK_SAT" "$SEED_LIGHT_SAT" 2>/dev/null <<'PY' || echo "$seed $MATUGEN_SCHEME"
import colorsys, sys
h, role, default = sys.argv[1:4]
grey, dsat, lsat = (float(x) for x in sys.argv[4:7])
r, g, b = (int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
hue, s, v = colorsys.rgb_to_hsv(r, g, b)
if s < grey:
    print(h, "scheme-neutral")                      # pure grey: nothing to tint with
elif role in ("dark", "light"):
    if role == "dark":
        s2, v2, scheme = max(s, dsat), 0.55, default            # deep and rich
    else:
        s2, v2, scheme = max(s, lsat), 0.75, "scheme-tonal-spot"  # soft pastel
    r, g, b = colorsys.hsv_to_rgb(hue, s2, v2)
    print("#%02x%02x%02x" % tuple(round(x * 255) for x in (r, g, b)), scheme)
else:
    print(h, default)
PY
        )
        echo "$(date +%T) role=$role seed=$seed -> using $useed scheme=$stype mode=$smode" >> "$CACHE_DIR/seed.log"
        if matugen color hex "$useed" -m "$smode" -t "$stype" 2>>"$CACHE_DIR/seed.log"; then
            done_seed=1
            # what the theme actually became (to see why a pick looks wrong)
            python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));c=d.get("colors",d);print("   result: accent="+str(c.get("onWallAccent"))+" bg="+str(c.get("bg"))+" fg="+str(c.get("fg")))' \
                "$HOME/.config/quickshell/theme.wallpaper.json" >> "$CACHE_DIR/seed.log" 2>&1 || true
        else
            warn "matugen could not use $seed (see $CACHE_DIR/seed.log); using the wallpaper's own colour"
        fi
    fi
    if (( ! done_seed )); then
        if ! matugen image -m "$MATUGEN_MODE" -t "$MATUGEN_SCHEME" \
            --source-color-index 0 "$img"; then
            warn "matugen failed; the wallpaper was still applied"
            return 0
        fi
    fi

    # 2. reload everything together
    reload_all

    # 3. spicetify is slow, so keep it detached
    if [[ -x "$SPICETIFY_SCRIPT" ]]; then
        nohup "$SPICETIFY_SCRIPT" >/dev/null 2>&1 &
        disown || true
    else
        warn "spicetify refresh skipped: $SPICETIFY_SCRIPT missing or not executable"
    fi
}

# ───────────── Main ─────────────
pick_backend

wallpaper=$(choose_wallpaper "${1:-}")
ext=${wallpaper##*.}; ext=${ext,,}

case "$ext" in
    gif|mp4|webm)
        have ffmpeg || die "ffmpeg is required to theme animated wallpapers"
        theme_image=$(make_poster "$wallpaper") \
            || die "could not extract a frame from $wallpaper"
        set_dynamic "$wallpaper" "$theme_image"
        ;;
    *)
        theme_image=$wallpaper
        set_static "$wallpaper"
        ;;
esac

printf '%s\n' "$wallpaper" > "$CURRENT_FILE"

if [[ -n "$WALL_LINK" ]]; then
    mkdir -p "$(dirname "$WALL_LINK")"
    ln -sfn "$theme_image" "$WALL_LINK"
fi

run_matugen "$theme_image" "${2:-}" "${3:-}"

# lock screen + login screen follow the wallpaper and theme
if ! "$HOME/.local/bin/wallpaper-sync" --wallpaper "$wallpaper" --skip-matugen; then
    echo "wallpaper-next: wallpaper sync failed; check the terminal output" >&2
fi
