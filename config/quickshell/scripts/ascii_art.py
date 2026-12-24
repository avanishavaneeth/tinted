#!/usr/bin/env python3
"""
ascii_art.py — ASCII / Unicode art renderer for the Quickshell WidgetMaker.

Place at:  <your quickshell config>/scripts/ascii_art.py
Stdlib only. `pyfiglet` is optional and unlocks hundreds of extra fonts
(`--font fig:<name>`, e.g. fig:calvin_s, fig:future, fig:pagga).

How it works
------------
* One 5x7 bitmap font drives six *styles* (block, mini, pixel, shadow,
  braille, dots) so every glyph is guaranteed consistent and full A-Z / 0-9.
* Hand drawn FIGlet-style fonts (ansi, slant, bubble) are normalised: every
  glyph is padded to equal width/height so columns never drift.
* Auto-fit: when --cols/--rows are given and the requested font would
  overflow, every font is rendered and the biggest one that fits is used.
* --watch keeps running and prints one frame per change, frames separated by
  a form-feed (\\f), which is what WidgetMaker reads.

Examples
--------
  ascii_art.py --font ansi --seconds --date
  ascii_art.py --font shadow --text "hello world" --cols 60
  ascii_art.py --watch --font braille --blink
"""
import argparse
import os
import sys
import time
from datetime import datetime
from functools import lru_cache

# --------------------------------------------------------------------------
# 5x7 bitmap font  ('#' = lit pixel)
# --------------------------------------------------------------------------
BITMAP = {
    "0": [" ### ", "#   #", "#  ##", "# # #", "##  #", "#   #", " ### "],
    "1": ["  #  ", " ##  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "],
    "2": [" ### ", "#   #", "    #", "   # ", "  #  ", " #   ", "#####"],
    "3": [" ### ", "#   #", "    #", "  ## ", "    #", "#   #", " ### "],
    "4": ["   # ", "  ## ", " # # ", "#  # ", "#####", "   # ", "   # "],
    "5": ["#####", "#    ", "#### ", "    #", "    #", "#   #", " ### "],
    "6": ["  ## ", " #   ", "#    ", "#### ", "#   #", "#   #", " ### "],
    "7": ["#####", "    #", "   # ", "  #  ", "  #  ", "  #  ", "  #  "],
    "8": [" ### ", "#   #", "#   #", " ### ", "#   #", "#   #", " ### "],
    "9": [" ### ", "#   #", "#   #", " ####", "    #", "   # ", " ##  "],
    "A": [" ### ", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"],
    "B": ["#### ", "#   #", "#   #", "#### ", "#   #", "#   #", "#### "],
    "C": [" ### ", "#   #", "#    ", "#    ", "#    ", "#   #", " ### "],
    "D": ["#### ", "#   #", "#   #", "#   #", "#   #", "#   #", "#### "],
    "E": ["#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#####"],
    "F": ["#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#    "],
    "G": [" ### ", "#   #", "#    ", "# ###", "#   #", "#   #", " ####"],
    "H": ["#   #", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"],
    "I": [" ### ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", " ### "],
    "J": ["  ###", "   # ", "   # ", "   # ", "   # ", "#  # ", " ##  "],
    "K": ["#   #", "#  # ", "# #  ", "##   ", "# #  ", "#  # ", "#   #"],
    "L": ["#    ", "#    ", "#    ", "#    ", "#    ", "#    ", "#####"],
    "M": ["#   #", "## ##", "# # #", "# # #", "#   #", "#   #", "#   #"],
    "N": ["#   #", "##  #", "# # #", "#  ##", "#   #", "#   #", "#   #"],
    "O": [" ### ", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "],
    "P": ["#### ", "#   #", "#   #", "#### ", "#    ", "#    ", "#    "],
    "Q": [" ### ", "#   #", "#   #", "#   #", "# # #", "#  # ", " ## #"],
    "R": ["#### ", "#   #", "#   #", "#### ", "# #  ", "#  # ", "#   #"],
    "S": [" ####", "#    ", "#    ", " ### ", "    #", "    #", "#### "],
    "T": ["#####", "  #  ", "  #  ", "  #  ", "  #  ", "  #  ", "  #  "],
    "U": ["#   #", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "],
    "V": ["#   #", "#   #", "#   #", "#   #", "#   #", " # # ", "  #  "],
    "W": ["#   #", "#   #", "#   #", "# # #", "# # #", "## ##", "#   #"],
    "X": ["#   #", "#   #", " # # ", "  #  ", " # # ", "#   #", "#   #"],
    "Y": ["#   #", "#   #", " # # ", "  #  ", "  #  ", "  #  ", "  #  "],
    "Z": ["#####", "    #", "   # ", "  #  ", " #   ", "#    ", "#####"],
    ":": [" ", " ", "#", " ", "#", " ", " "],
    ".": [" ", " ", " ", " ", " ", " ", "#"],
    ",": [" ", " ", " ", " ", " ", "#", "#"],
    "-": ["   ", "   ", "   ", "###", "   ", "   ", "   "],
    "_": ["     ", "     ", "     ", "     ", "     ", "     ", "#####"],
    "/": ["    #", "    #", "   # ", "  #  ", " #   ", "#    ", "#    "],
    "!": ["#", "#", "#", "#", "#", " ", "#"],
    "?": [" ### ", "#   #", "    #", "   # ", "  #  ", "     ", "  #  "],
    "'": ["#", "#", " ", " ", " ", " ", " "],
    " ": ["   ", "   ", "   ", "   ", "   ", "   ", "   "],
}

BLINK_OFF = "\x01"  # a colon-sized blank, used for the clock blink


def bitmap_matrix(text, gap=1):
    glyphs = []
    for ch in text:
        if ch == BLINK_OFF:
            glyphs.append([" " * len(r) for r in BITMAP[":"]])
        else:
            glyphs.append(BITMAP.get(ch.upper(), BITMAP["?"]))
    if not glyphs:
        return []
    return [(" " * gap).join(g[r] for g in glyphs) for r in range(7)]


# ---- renderers: pixel matrix -> list[str] --------------------------------
def r_half(rows, sx):
    """Half-block pixels: two pixel rows per text row (crisp and compact)."""
    if len(rows) % 2:
        rows = rows + [" " * len(rows[0])]
    out = []
    for i in range(0, len(rows), 2):
        line = ""
        for a, b in zip(rows[i], rows[i + 1]):
            top, bot = a == "#", b == "#"
            ch = "█" if top and bot else "▀" if top else "▄" if bot else " "
            line += ch * sx
        out.append(line)
    return out


def r_pixel(rows):
    return ["".join("██" if c == "#" else "  " for c in r) for r in rows]


def r_shadow(rows):
    """Full blocks plus a diagonal ░ drop shadow."""
    h, w = len(rows), len(rows[0])

    def lit(r, c):
        return 0 <= r < h and 0 <= c < w and rows[r][c] == "#"

    out = []
    for r in range(h + 1):
        line = ""
        for c in range(w + 1):
            if lit(r, c):
                line += "██"
            elif lit(r - 1, c - 1):
                line += "░░"
            else:
                line += "  "
        out.append(line)
    return out


def r_braille(rows, scale=2):
    """2x4 braille cells; every pixel becomes a scale x scale dot block."""
    dots = []
    for r in rows:
        expanded = "".join(c * scale for c in r)
        dots.extend([expanded] * scale)
    while len(dots) % 4:
        dots.append(" " * len(dots[0]))
    width = len(dots[0])
    if width % 2:
        dots = [d + " " for d in dots]
        width += 1
    bit = {(0, 0): 0x01, (0, 1): 0x02, (0, 2): 0x04, (1, 0): 0x08,
           (1, 1): 0x10, (1, 2): 0x20, (0, 3): 0x40, (1, 3): 0x80}
    out = []
    for y in range(0, len(dots), 4):
        line = ""
        for x in range(0, width, 2):
            v = 0
            for (dx, dy), b in bit.items():
                if dots[y + dy][x + dx] == "#":
                    v |= b
            line += chr(0x2800 + v)
        out.append(line)
    return out


def r_dots(rows):
    """LED-matrix look: lit '●', unlit '·'."""
    return ["".join("● " if c == "#" else "· " for c in r).rstrip() for r in rows]


BITMAP_STYLES = {
    "block": lambda m: r_half(m, 2),
    "mini": lambda m: r_half(m, 1),
    "pixel": r_pixel,
    "shadow": r_shadow,
    "braille": r_braille,
    "dots": r_dots,
}

# --------------------------------------------------------------------------
# Hand drawn fonts (normalised on load)
# --------------------------------------------------------------------------
ANSI = {  # "ANSI Shadow"
    "0": [" ██████╗ ", "██╔═████╗", "██║██╔██║", "████╔╝██║", "╚██████╔╝", " ╚═════╝ "],
    "1": [" ██╗", "███║", "╚██║", " ██║", " ██║", " ╚═╝"],
    "2": ["██████╗ ", "╚════██╗", " █████╔╝", "██╔═══╝ ", "███████╗", "╚══════╝"],
    "3": ["██████╗ ", "╚════██╗", " █████╔╝", " ╚═══██╗", "██████╔╝", "╚═════╝ "],
    "4": ["██╗  ██╗", "██║  ██║", "███████║", "╚════██║", "     ██║", "     ╚═╝"],
    "5": ["███████╗", "██╔════╝", "███████╗", "╚════██║", "███████║", "╚══════╝"],
    "6": [" ██████╗ ", "██╔════╝ ", "███████╗ ", "██╔═══██╗", "╚██████╔╝", " ╚═════╝ "],
    "7": ["███████╗", "╚════██║", "    ██╔╝", "   ██╔╝ ", "   ██║  ", "   ╚═╝  "],
    "8": [" █████╗ ", "██╔══██╗", "╚█████╔╝", "██╔══██╗", "╚█████╔╝", " ╚════╝ "],
    "9": [" █████╗ ", "██╔══██╗", "╚██████║", " ╚═══██║", " █████╔╝", " ╚════╝ "],
    ":": ["   ", "██╗", "╚═╝", "██╗", "╚═╝", "   "],
    ".": ["   ", "   ", "   ", "   ", "██╗", "╚═╝"],
    "-": ["      ", "      ", "█████╗", "╚════╝", "      ", "      "],
    "A": [" █████╗ ", "██╔══██╗", "███████║", "██╔══██║", "██║  ██║", "╚═╝  ╚═╝"],
    "B": ["██████╗ ", "██╔══██╗", "██████╔╝", "██╔══██╗", "██████╔╝", "╚═════╝ "],
    "C": [" ██████╗", "██╔════╝", "██║     ", "██║     ", "╚██████╗", " ╚═════╝"],
    "D": ["██████╗ ", "██╔══██╗", "██║  ██║", "██║  ██║", "██████╔╝", "╚═════╝ "],
    "E": ["███████╗", "██╔════╝", "█████╗  ", "██╔══╝  ", "███████╗", "╚══════╝"],
    "F": ["███████╗", "██╔════╝", "█████╗  ", "██╔══╝  ", "██║     ", "╚═╝     "],
    "G": [" ██████╗ ", "██╔════╝ ", "██║  ███╗", "██║   ██║", "╚██████╔╝", " ╚═════╝ "],
    "H": ["██╗  ██╗", "██║  ██║", "███████║", "██╔══██║", "██║  ██║", "╚═╝  ╚═╝"],
    "I": ["██╗", "██║", "██║", "██║", "██║", "╚═╝"],
    "J": ["     ██╗", "     ██║", "     ██║", "██   ██║", "╚█████╔╝", " ╚════╝ "],
    "K": ["██╗  ██╗", "██║ ██╔╝", "█████╔╝ ", "██╔═██╗ ", "██║  ██╗", "╚═╝  ╚═╝"],
    "L": ["██╗     ", "██║     ", "██║     ", "██║     ", "███████╗", "╚══════╝"],
    "M": ["███╗   ███╗", "████╗ ████║", "██╔████╔██║", "██║╚██╔╝██║", "██║ ╚═╝ ██║", "╚═╝     ╚═╝"],
    "N": ["███╗   ██╗", "████╗  ██║", "██╔██╗ ██║", "██║╚██╗██║", "██║ ╚████║", "╚═╝  ╚═══╝"],
    "O": [" ██████╗ ", "██╔═══██╗", "██║   ██║", "██║   ██║", "╚██████╔╝", " ╚═════╝ "],
    "P": ["██████╗ ", "██╔══██╗", "██████╔╝", "██╔═══╝ ", "██║     ", "╚═╝     "],
    "Q": [" ██████╗ ", "██╔═══██╗", "██║   ██║", "██║▄▄ ██║", "╚██████╔╝", " ╚══▀▀═╝ "],
    "R": ["██████╗ ", "██╔══██╗", "██████╔╝", "██╔══██╗", "██║  ██║", "╚═╝  ╚═╝"],
    "S": ["███████╗", "██╔════╝", "███████╗", "╚════██║", "███████║", "╚══════╝"],
    "T": ["████████╗", "╚══██╔══╝", "   ██║   ", "   ██║   ", "   ██║   ", "   ╚═╝   "],
    "U": ["██╗   ██╗", "██║   ██║", "██║   ██║", "██║   ██║", "╚██████╔╝", " ╚═════╝ "],
    "V": ["██╗   ██╗", "██║   ██║", "██║   ██║", "╚██╗ ██╔╝", " ╚████╔╝ ", "  ╚═══╝  "],
    "W": ["██╗    ██╗", "██║    ██║", "██║ █╗ ██║", "██║███╗██║", "╚███╔███╔╝", " ╚══╝╚══╝ "],
    "X": ["██╗  ██╗", "╚██╗██╔╝", " ╚███╔╝ ", " ██╔██╗ ", "██╔╝ ██╗", "╚═╝  ╚═╝"],
    "Y": ["██╗   ██╗", "╚██╗ ██╔╝", " ╚████╔╝ ", "  ╚██╔╝  ", "   ██║   ", "   ╚═╝   "],
    "Z": ["███████╗", "╚══███╔╝", "  ███╔╝ ", " ███╔╝  ", "███████╗", "╚══════╝"],
    " ": ["   ", "   ", "   ", "   ", "   ", "   "],
}

SLANT = {
    "0": ["  ___ ", " / _ \\", "/ (_) /", "\\___/  "],
    "1": ["  ___ ", " <  / ", " / /  ", "/_/   "],
    "2": ["  ___ ", " |_  |", " / __/ ", "/____/ "],
    "3": ["  ____", " |_  /", " _/_ <", "/____/"],
    "4": ["  ____", " / / /", "/_  _/", " /_/  "],
    "5": ["  ____", " / __/", "/__ \\ ", "/___/ "],
    "6": ["  ____", " / __/", "/ _ \\ ", "\\___/ "],
    "7": [" ____ ", "/_  / ", " / /  ", "/_/   "],
    "8": ["  ___ ", " ( _ )", "/ _  |", "\\___/ "],
    "9": ["  ___ ", " / _ \\", " \\_, /", "/___/ "],
    ":": [" _ ", "(_)", " _ ", "(_)"],
    ".": ["   ", "   ", " _ ", "(_)"],
    "-": ["      ", "      ", " ____ ", "/___/ "],
    "A": ["   ___ ", "  / _ |", " / __ |", "/_/ |_|"],
    "B": ["   ___ ", "  / _ )", " / _  |", "/____/ "],
    "C": ["  _____", " / ___/", "/ /__  ", "\\___/  "],
    "D": ["   ___ ", "  / _ \\", " / // /", "/____/ "],
    "E": ["  ____", " / __/", "/ _/  ", "/___/ "],
    "F": ["  ____", " / __/", "/ _/  ", "/_/   "],
    "G": ["  _____", " / ___/", "/ (_ / ", "\\___/  "],
    "H": ["  __ __", " / // /", "/ _  / ", "/_//_/ "],
    "I": ["  ____", " /  _/", "_/ /  ", "/___/ "],
    "J": ["     __", "  __ / /", " / // / ", " \\___/  "],
    "K": ["  __ __", " / //_/", "/ ,<   ", "/_/|_| "],
    "L": ["  __  ", " / /  ", "/ /__ ", "/____/"],
    "M": ["   __  ___", "  /  |/  /", " / /|_/ / ", "/_/  /_/  "],
    "N": ["   _  __", "  / |/ /", " /    / ", "/_/|_/  "],
    "O": ["  ____ ", " / __ \\", "/ /_/ /", "\\____/ "],
    "P": ["   ___ ", "  / _ \\", " / ___/", "/_/    "],
    "Q": ["  ____ ", " / __ \\", "/ /_/ /", "\\___\\_\\"],
    "R": ["   ___ ", "  / _ \\", " / , _/", "/_/|_| "],
    "S": ["  ____", " / __/", "_\\ \\  ", "/___/ "],
    "T": [" ______", "/_  __/", " / /   ", "/_/    "],
    "U": ["  __  __", " / / / /", "/ /_/ / ", "\\____/  "],
    "V": [" _   __", "| | / /", "| |/ / ", "|___/  "],
    "W": [" _      __", "| | /| / /", "| |/ |/ / ", "|__/|__/  "],
    "X": ["  _  __", " | |/_/", " _>  < ", "/_/|_| "],
    "Y": [" __  __", " \\ \\/ /", "  \\  / ", "  /_/  "],
    "Z": [" ____", "/_  /", " / /_", "/___/"],
    " ": ["   ", "   ", "   ", "   "],
}

BUBBLE = {
    "0": ["╭─╮", "│ │", "╰─╯"], "1": [" ╭┤", "  │", "  ╵"],
    "2": ["╭─╮", "╭─╯", "╰──"], "3": ["╭─╮", " ─┤", "╰─╯"],
    "4": ["╷ ╷", "╰─┤", "  ╵"], "5": ["╭──", "╰─╮", "╰─╯"],
    "6": ["╭─╮", "├─╮", "╰─╯"], "7": ["──╮", "  │", "  ╵"],
    "8": ["╭─╮", "├─┤", "╰─╯"], "9": ["╭─╮", "╰─┤", "╰─╯"],
    ":": ["   ", " ● ", " ● "], ".": ["  ", "  ", " ●"], "-": ["   ", "───", "   "],
    "A": ["╭─╮", "├─┤", "╵ ╵"], "B": ["┌─╮", "├─┤", "└─╯"],
    "C": ["╭─╮", "│  ", "╰─╯"], "D": ["┌─╮", "│ │", "└─╯"],
    "E": ["╭──", "├─ ", "╰──"], "F": ["╭──", "├─ ", "╵  "],
    "G": ["╭─╮", "│ ┬", "╰─╯"], "H": ["╷ ╷", "├─┤", "╵ ╵"],
    "I": ["───", " │ ", "───"], "J": ["  ╷", "  │", "╰─╯"],
    "K": ["╷ ╱", "├< ", "╵ ╲"], "L": ["╷  ", "│  ", "╰──"],
    "M": ["╭┬╮", "│││", "╵ ╵"], "N": ["╭╮╷", "│││", "╵╰╯"],
    "O": ["╭─╮", "│ │", "╰─╯"], "P": ["╭─╮", "├─╯", "╵  "],
    "Q": ["╭─╮", "│ │", "╰─╳"], "R": ["╭─╮", "├─╯", "╵ ╲"],
    "S": ["╭─╮", "╰─╮", "╰─╯"], "T": ["───", " │ ", " ╵ "],
    "U": ["╷ ╷", "│ │", "╰─╯"], "V": ["╷ ╷", "│ │", " ╰╯"],
    "W": ["╷ ╷", "│││", "╰┴╯"], "X": ["╲ ╱", " ╳ ", "╱ ╲"],
    "Y": ["╲ ╱", " ╳ ", " ╵ "], "Z": ["──╮", " ╱ ", "╰──"],
    " ": ["  ", "  ", "  "],
}

HAND_FONTS = {  # name -> (glyph dict, gap between glyphs)
    "ansi": (ANSI, 0),
    "slant": (SLANT, 1),
    "bubble": (BUBBLE, 1),
}


def compose_glyphs(font, text, gap):
    """Pad every glyph to a uniform width/height, then join them."""
    height = max(len(v) for v in font.values())
    glyphs = []
    for ch in text:
        if ch == BLINK_OFF:
            g = [" " * len(r) for r in font[":"]]
        else:
            g = font.get(ch.upper())
            if g is None:
                g = [" " * 3] * height
        w = max(len(r) for r in g)
        g = [r.ljust(w) for r in g] + [" " * w] * (height - len(g))
        glyphs.append(g)
    if not glyphs:
        return []
    return [(" " * gap).join(g[r] for g in glyphs) for r in range(height)]


def render_figlet(name, text, cols):
    from pyfiglet import Figlet  # optional dependency

    fig = Figlet(font=name, width=max(cols, 240) if cols else 1000, justify="left")
    return fig.renderText(text.replace(BLINK_OFF, " ")).split("\n")


# --------------------------------------------------------------------------
# Pipeline
# --------------------------------------------------------------------------
ALL_BUILTIN = ["ansi", "block", "mini", "shadow", "pixel", "braille", "dots", "slant", "bubble"]


def normalise(lines):
    """rstrip, drop blank top/bottom rows, pad to equal width."""
    lines = [l.rstrip() for l in lines]
    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    if not lines:
        return []
    # trim common left margin
    lead = min(len(l) - len(l.lstrip()) for l in lines if l.strip())
    lines = [l[lead:] for l in lines]
    w = max(len(l) for l in lines)
    return [l.ljust(w) for l in lines]


@lru_cache(maxsize=256)
def render_font(font, text, cols=0):
    # Cached: the live clock re-renders the same strings (and, when auto-fitting,
    # every built-in font) over and over. Callers never mutate the returned list.
    try:
        if font.startswith("fig:"):
            return normalise(render_figlet(font[4:], text, cols))
        if font in HAND_FONTS:
            glyphs, gap = HAND_FONTS[font]
            return normalise(compose_glyphs(glyphs, text, gap))
        style = BITMAP_STYLES.get(font, BITMAP_STYLES["block"])
        matrix = bitmap_matrix(text)
        return normalise(style(matrix)) if matrix else []
    except Exception as exc:  # pyfiglet missing / unknown font
        sys.stderr.write("ascii_art: %s -> %s\n" % (font, exc))
        return normalise(compose_glyphs(ANSI, text, 0))


def pick(font, text, cols, rows, extra_rows):
    """Return the lines for `font`, or the biggest font that fits."""
    first = render_font(font, text, cols)
    if not cols and not rows:
        return first

    def fits(lines):
        if not lines:
            return True
        if cols and len(lines[0]) > cols:
            return False
        if rows and len(lines) + extra_rows > rows:
            return False
        return True

    if fits(first):
        return first
    best, best_area = None, -1
    smallest, smallest_area = first, len(first) * (len(first[0]) if first else 0)
    for name in ALL_BUILTIN:
        cand = render_font(name, text, cols)
        if not cand:
            continue
        area = len(cand) * len(cand[0])
        if area < smallest_area:
            smallest, smallest_area = cand, area
        if fits(cand) and area > best_area:
            best, best_area = cand, area
    return best or smallest


def clock_text(now, h24, seconds, blink_off):
    hour = now.hour if h24 else (now.hour % 12 or 12)
    s = ("%02d" % hour) if h24 else str(hour)
    sep = BLINK_OFF if blink_off else ":"
    s += sep + "%02d" % now.minute
    if seconds:
        s += sep + "%02d" % now.second
    return s


def build(args):
    now = datetime.now()
    custom = bool(args.text.strip())
    meta = []
    if custom:
        text = args.text
    else:
        blink_off = args.blink and not args.seconds and now.second % 2 == 1
        if args.font.startswith("fig:"):
            blink_off = False
        text = clock_text(now, args.h24, args.seconds, blink_off)
        if not args.h24:
            meta.append(now.strftime("%p"))
    if args.date:
        meta.append(now.strftime("%a %d %b %Y").upper())
    meta_line = "  ·  ".join(meta)

    art = pick(args.font, text, args.cols, args.rows, 2 if meta_line else 0)
    if not art:
        return ""
    width = max(len(art[0]), len(meta_line))
    just = {"left": str.ljust, "right": str.rjust}.get(args.align, str.center)
    out = [just(l, width) for l in art]
    if meta_line:
        out += [" " * width, just(meta_line, width)]
    return "\n".join(l.rstrip() for l in out)


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass
    ap = argparse.ArgumentParser(description="ASCII art text / clock renderer")
    ap.add_argument("--font", default="ansi", help="ansi|block|mini|shadow|pixel|braille|dots|slant|bubble|fig:<name>")
    ap.add_argument("--text", default="", help="text to render (blank = live clock)")
    ap.add_argument("--cols", type=int, default=0, help="available character columns (enables auto-fit)")
    ap.add_argument("--rows", type=int, default=0, help="available character rows (enables auto-fit)")
    ap.add_argument("--align", default="center", choices=["left", "center", "right"])
    ap.add_argument("--24h", dest="h24", action="store_true")
    ap.add_argument("--seconds", action="store_true")
    ap.add_argument("--date", action="store_true", help="add AM/PM + date line")
    ap.add_argument("--blink", action="store_true", help="blink the colon when seconds are hidden")
    ap.add_argument("--watch", action="store_true", help="stream frames separated by form-feed")
    ap.add_argument("--list", action="store_true", help="list built-in fonts")
    args = ap.parse_args()

    if args.list:
        print("\n".join(ALL_BUILTIN))
        return

    if not args.watch:
        print(build(args))
        return

    parent = os.getppid()
    static = bool(args.text.strip()) and not args.date
    last = None
    while True:
        frame = build(args)
        if frame != last:
            try:
                sys.stdout.write(frame + "\f")
                sys.stdout.flush()
            except (BrokenPipeError, OSError):
                return
            last = frame
        if os.getppid() != parent:  # quickshell went away
            return
        if static:
            delay = 5
        elif args.seconds or (args.blink and not args.font.startswith("fig:")):
            delay = max(0.05, 1.0 - (time.time() % 1.0)) + 0.004
        else:
            # only the minute (or the date) can change: sleep to the next minute,
            # in slices short enough to notice quickshell going away
            delay = min(5.0, max(0.05, 60.0 - (time.time() % 60.0)) + 0.004)
        time.sleep(delay)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
