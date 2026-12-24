#!/usr/bin/env python3
"""Fetch time-synced lyrics for ClockDrawer from LRCLIB (https://lrclib.net).

Usage: lyrics.py <title> <artist> [duration_seconds]
Prints one JSON line:
  {"title": ..., "status": "synced"|"plain"|"instrumental"|"none"|"error",
   "lines": [{"t": 12.3, "text": "..."}], "plain": "..."}
Results that were found are cached in ~/.cache/clockdrawer-lyrics/.
"""
import hashlib
import json
import os
import re
import sys
import urllib.parse
import urllib.request

API = "https://lrclib.net/api"
UA = "ClockDrawer/1.0 (Quickshell widget)"
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "clockdrawer-lyrics")
STAMP = re.compile(r"\[(\d+):(\d+(?:[.:]\d+)?)\]")
JUNK = re.compile(
    r"\s*[\(\[][^\)\]]*\b(official|videos?|audio|lyrics?|remaster\w*|visuali[sz]er|mv|hd|4k)\b[^\)\]]*[\)\]]",
    re.I,
)


def parse_lrc(text):
    out = []
    for raw in (text or "").splitlines():
        stamps = STAMP.findall(raw)
        if not stamps:
            continue
        body = STAMP.sub("", raw).strip()
        for minutes, seconds in stamps:
            t = int(minutes) * 60 + float(seconds.replace(":", "."))
            out.append({"t": round(t, 2), "text": body or "♪"})
    out.sort(key=lambda line: line["t"])
    # Collapse repeated rests so the view doesn't fill with empty beats.
    cleaned = []
    for line in out:
        if cleaned and line["text"] == "♪" and cleaned[-1]["text"] == "♪":
            continue
        cleaned.append(line)
    return cleaned


def clean_title(title):
    return JUNK.sub("", title or "").strip()


def clean_artist(artist):
    artist = re.sub(r"\s*-\s*Topic$", "", artist or "", flags=re.I)
    return artist.strip()


def get_json(path, params):
    url = API + path + "?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(request, timeout=8) as response:
        return json.loads(response.read().decode("utf-8"))


def pick(results, duration):
    """Best search hit: prefer synced lyrics, then the closest track length."""
    best, best_score = None, None
    for item in results or []:
        if not isinstance(item, dict):
            continue
        score = 0
        if item.get("syncedLyrics"):
            score -= 1000
        if item.get("instrumental"):
            score -= 10
        if duration and item.get("duration"):
            score += abs(float(item["duration"]) - duration)
        if best_score is None or score < best_score:
            best, best_score = item, score
    return best


def lookup(title, artist, duration):
    params = {"track_name": title, "artist_name": artist}
    if duration:
        params["duration"] = str(int(round(duration)))
    try:
        return get_json("/get", params)
    except Exception:
        pass
    try:
        hits = get_json("/search", {"track_name": title, "artist_name": artist})
        found = pick(hits, duration)
        if found:
            return found
        hits = get_json("/search", {"q": (title + " " + artist).strip()})
        return pick(hits, duration)
    except Exception:
        return None


def build(title, record):
    if not record:
        return {"title": title, "status": "none", "lines": [], "plain": ""}
    synced = parse_lrc(record.get("syncedLyrics") or "")
    if synced:
        return {"title": title, "status": "synced", "lines": synced, "plain": ""}
    plain = (record.get("plainLyrics") or "").strip()
    if plain:
        return {"title": title, "status": "plain", "lines": [], "plain": plain}
    if record.get("instrumental"):
        return {"title": title, "status": "instrumental", "lines": [], "plain": ""}
    return {"title": title, "status": "none", "lines": [], "plain": ""}


def main():
    title_in = sys.argv[1] if len(sys.argv) > 1 else ""
    artist_in = sys.argv[2] if len(sys.argv) > 2 else ""
    try:
        duration = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
    except ValueError:
        duration = 0.0

    title, artist = clean_title(title_in), clean_artist(artist_in)
    if not title:
        print(json.dumps({"title": title_in, "status": "none", "lines": [], "plain": ""}), flush=True)
        return

    key = hashlib.sha1((title.lower() + "|" + artist.lower()).encode("utf-8")).hexdigest()
    path = os.path.join(CACHE, key + ".json")
    try:
        with open(path, encoding="utf-8") as f:
            cached = json.load(f)
        cached["title"] = title_in
        print(json.dumps(cached, ensure_ascii=False), flush=True)
        return
    except Exception:
        pass

    result = build(title_in, lookup(title, artist, duration))
    if result["status"] in ("synced", "plain", "instrumental"):
        try:
            os.makedirs(CACHE, exist_ok=True)
            with open(path, "w", encoding="utf-8") as f:
                json.dump(result, f, ensure_ascii=False)
        except Exception:
            pass
    print(json.dumps(result, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(json.dumps({"title": sys.argv[1] if len(sys.argv) > 1 else "", "status": "error",
                          "lines": [], "plain": "", "error": str(error)}), flush=True)
