#!/usr/bin/env python3
"""
GTK Live Theme Reload Engine for Matugen
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional

HOME = Path.home()
CONFIG_DIR = HOME / ".config"
MATUGEN_DIR = CONFIG_DIR / "matugen"
GTK3_DIR = CONFIG_DIR / "gtk-3.0"
GTK4_DIR = CONFIG_DIR / "gtk-4.0"
GTK3_SETTINGS = GTK3_DIR / "settings.ini"
GTK4_SETTINGS = GTK4_DIR / "settings.ini"
GTK3_CSS = GTK3_DIR / "gtk.css"
GTK4_CSS = GTK4_DIR / "gtk.css"
DEFAULT_CONFIG = MATUGEN_DIR / "gtk-live-reload.toml"

INTERFACE_SCHEMA = "org.gnome.desktop.interface"
COLOR_SCHEME_KEY = "color-scheme"
GTK_THEME_KEY = "gtk-theme"
ICON_THEME_KEY = "icon-theme"
CURSOR_THEME_KEY = "cursor-theme"
CURSOR_SIZE_KEY = "cursor-size"
SAFE_TEMP_THEME = "Adwaita"

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s", datefmt="%H:%M:%S")
log = logging.getLogger("gtk-live-reload")


@dataclass
class GtkReloadConfig:
    mode: str = "default"
    gtk_theme: str = "Adwaita"
    icon_theme: str = "Adwaita"
    cursor_theme: str = "Adwaita"
    cursor_size: int = 24
    temp_theme: str = SAFE_TEMP_THEME
    force_gtk3_toggle: bool = True
    prefer_gsettings_for_gtk3: bool = True
    backup_enabled: bool = True
    dry_run: bool = False
    palette_json: Optional[Path] = None
    generate_gtk3_css: bool = True
    generate_gtk4_css: bool = True

    @classmethod
    def load(cls, path: Path | None = None) -> "GtkReloadConfig":
        cfg = cls()
        p = path or DEFAULT_CONFIG
        if not p.exists():
            return cfg
        try:
            try:
                import tomllib
                data = tomllib.loads(p.read_text())
            except ImportError:
                import tomli
                data = tomli.loads(p.read_text())
        except Exception as e:
            log.warning("Failed to parse %s: %s", p, e)
            return cfg
        section = data.get("gtk-live-reload", data)
        for key in ("mode", "gtk_theme", "icon_theme", "cursor_theme", "cursor_size",
                    "temp_theme", "force_gtk3_toggle", "prefer_gsettings_for_gtk3",
                    "backup_enabled", "generate_gtk3_css", "generate_gtk4_css"):
            if key in section:
                setattr(cfg, key, section[key])
        if "palette_json" in section and section["palette_json"]:
            cfg.palette_json = Path(os.path.expanduser(section["palette_json"]))
        return cfg


def run(cmd: List[str]) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True)


def gsettings_get(schema: str, key: str) -> Optional[str]:
    try:
        r = run(["gsettings", "get", schema, key])
        if r.returncode == 0:
            val = r.stdout.strip()
            if val.startswith("'") and val.endswith("'"):
                val = val[1:-1]
            return val
    except FileNotFoundError:
        pass
    return None


_SET_CACHE: Dict[tuple, str] = {}


def gsettings_set(schema: str, key: str, value: str, dry_run: bool = False, force: bool = False) -> bool:
    if dry_run:
        log.info("[dry-run] gsettings set %s %s %s", schema, key, value)
        return True
    # Skip repeats of a value already set during this run (icon/cursor/color-scheme were set several times).
    if not force and _SET_CACHE.get((schema, key)) == value:
        return True
    try:
        r = run(["gsettings", "set", schema, key, value])
        if r.returncode == 0:
            _SET_CACHE[(schema, key)] = value
        return r.returncode == 0
    except FileNotFoundError:
        log.error("gsettings not found")
        return False


def which(name: str) -> Optional[str]:
    return shutil.which(name)


BACKUP_ENABLED = True
BACKUP_KEEP = 3


def backup_file(path: Path) -> None:
    if not BACKUP_ENABLED or not path.exists():
        return
    ts = time.strftime("%Y%m%d-%H%M%S")
    bak = path.with_suffix(path.suffix + f".bak.{ts}")
    shutil.copy2(path, bak)
    log.info("Backup: %s", bak)
    # Keep only the newest few backups instead of one per run forever.
    for old in sorted(path.parent.glob(path.name + ".bak.*"))[:-BACKUP_KEEP]:
        try:
            old.unlink()
        except OSError:
            pass


def write_if_changed(path: Path, content: str) -> bool:
    """Write only when the content differs; back up only in that case."""
    try:
        if path.exists() and path.read_text() == content:
            log.info("Unchanged: %s", path)
            return False
    except OSError:
        pass
    backup_file(path)
    path.write_text(content)
    log.info("Wrote %s", path)
    return True


def ensure_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)


def theme_exists(theme_name: str, kind: str = "gtk") -> bool:
    if not theme_name:
        return False
    paths = []
    if kind == "gtk":
        paths = [HOME / ".themes" / theme_name, HOME / ".local/share/themes" / theme_name, Path("/usr/share/themes") / theme_name, Path("/run/current-system/sw/share/themes") / theme_name]
    else:
        paths = [HOME / ".icons" / theme_name, HOME / ".local/share/icons" / theme_name, Path("/usr/share/icons") / theme_name, Path("/run/current-system/sw/share/icons") / theme_name]
    return any(p.exists() for p in paths)


def write_gtk3_settings(theme: str, icon: str, cursor: str, cursor_size: int, prefer_dark: bool, dry_run: bool = False) -> bool:
    ensure_dir(GTK3_DIR)
    content = f"""[Settings]
gtk-theme-name={theme}
gtk-icon-theme-name={icon}
gtk-cursor-theme-name={cursor}
gtk-cursor-theme-size={cursor_size}
gtk-application-prefer-dark-theme={'1' if prefer_dark else '0'}
gtk-font-name=Sans 11
gtk-xft-antialias=1
gtk-xft-hinting=1
gtk-xft-hintstyle=hintslight
gtk-xft-rgba=rgb
"""
    if dry_run:
        log.info("[dry-run] would write %s", GTK3_SETTINGS)
        return True
    write_if_changed(GTK3_SETTINGS, content)
    return True


def notify_gtk3_theme_change(final_theme: str, temp_theme: str, dry_run: bool = False) -> bool:
    if not theme_exists(temp_theme, "gtk") or not theme_exists(final_theme, "gtk"):
        log.warning("Theme not found – skipping toggle")
        return False
    if dry_run:
        log.info("[dry-run] would toggle %s -> %s -> %s", final_theme, temp_theme, final_theme)
        return True
    if which("gsettings"):
        gsettings_set(INTERFACE_SCHEMA, GTK_THEME_KEY, temp_theme, force=True)
        time.sleep(0.15)
        gsettings_set(INTERFACE_SCHEMA, GTK_THEME_KEY, final_theme, force=True)
        log.info("GTK3 theme toggle completed")
        return True
    return True


def apply_gtk3(cfg: GtkReloadConfig) -> bool:
    prefer_dark = cfg.mode == "dark"
    ok = write_gtk3_settings(cfg.gtk_theme, cfg.icon_theme, cfg.cursor_theme, cfg.cursor_size, prefer_dark, cfg.dry_run)
    if not ok:
        return False
    if cfg.prefer_gsettings_for_gtk3 and which("gsettings"):
        gsettings_set(INTERFACE_SCHEMA, GTK_THEME_KEY, cfg.gtk_theme, cfg.dry_run)
        gsettings_set(INTERFACE_SCHEMA, ICON_THEME_KEY, cfg.icon_theme, cfg.dry_run)
        gsettings_set(INTERFACE_SCHEMA, CURSOR_THEME_KEY, cfg.cursor_theme, cfg.dry_run)
        gsettings_set(INTERFACE_SCHEMA, CURSOR_SIZE_KEY, str(cfg.cursor_size), cfg.dry_run)
    if cfg.force_gtk3_toggle:
        notify_gtk3_theme_change(cfg.gtk_theme, cfg.temp_theme, cfg.dry_run)
    return True


def color_scheme_value(mode: str) -> str:
    return {"dark": "prefer-dark", "light": "prefer-light"}.get(mode, "default")


def apply_gtk4(cfg: GtkReloadConfig) -> bool:
    scheme = color_scheme_value(cfg.mode)
    ok = gsettings_set(INTERFACE_SCHEMA, COLOR_SCHEME_KEY, scheme, cfg.dry_run)
    gsettings_set(INTERFACE_SCHEMA, ICON_THEME_KEY, cfg.icon_theme, cfg.dry_run)
    gsettings_set(INTERFACE_SCHEMA, CURSOR_THEME_KEY, cfg.cursor_theme, cfg.dry_run)
    gsettings_set(INTERFACE_SCHEMA, CURSOR_SIZE_KEY, str(cfg.cursor_size), cfg.dry_run)
    ensure_dir(GTK4_DIR)
    if not cfg.dry_run:
        content = f"""[Settings]
gtk-application-prefer-dark-theme={'1' if cfg.mode == 'dark' else '0'}
gtk-theme-name={cfg.gtk_theme}
gtk-icon-theme-name={cfg.icon_theme}
gtk-cursor-theme-name={cfg.cursor_theme}
gtk-cursor-theme-size={cfg.cursor_size}
"""
        write_if_changed(GTK4_SETTINGS, content)
    return ok


def portal_color_scheme() -> Optional[str]:
    if not which("gdbus"):
        return None
    try:
        r = run(["gdbus", "call", "--session", "--dest", "org.freedesktop.portal.Desktop",
                 "--object-path", "/org/freedesktop/portal/desktop",
                 "--method", "org.freedesktop.portal.Settings.Read",
                 "org.freedesktop.appearance", "color-scheme"])
        if r.returncode != 0:
            return None
        out = r.stdout.strip()
        if "uint32 1" in out:
            return "prefer-dark"
        if "uint32 2" in out:
            return "prefer-light"
        return "default"
    except Exception:
        return None


def apply_portal(cfg: GtkReloadConfig) -> bool:
    scheme = color_scheme_value(cfg.mode)
    ok = gsettings_set(INTERFACE_SCHEMA, COLOR_SCHEME_KEY, scheme, cfg.dry_run)
    if cfg.dry_run:
        return True
    time.sleep(0.2)
    reported = portal_color_scheme()
    if reported is None:
        log.warning("Could not query portal")
        return ok
    log.info("Portal reports color-scheme = %s", reported)
    return True


def apply_icons(cfg: GtkReloadConfig) -> bool:
    return gsettings_set(INTERFACE_SCHEMA, ICON_THEME_KEY, cfg.icon_theme, cfg.dry_run)


def apply_cursor(cfg: GtkReloadConfig) -> bool:
    ok1 = gsettings_set(INTERFACE_SCHEMA, CURSOR_THEME_KEY, cfg.cursor_theme, cfg.dry_run)
    ok2 = gsettings_set(INTERFACE_SCHEMA, CURSOR_SIZE_KEY, str(cfg.cursor_size), cfg.dry_run)
    return ok1 and ok2


def load_palette(path: Path) -> Dict[str, Any]:
    if not path or not path.exists():
        return {}
    try:
        return json.loads(path.read_text())
    except Exception:
        return {}


def generate_gtk_css(palette: Dict[str, Any], is_dark: bool) -> str:
    def c(keys: tuple, fallback: str) -> str:
        colors = palette.get("colors", {})
        for key in keys:
            if key in palette:
                return str(palette[key])
            if key in colors:
                return str(colors[key])
        return fallback

    # theme.wallpaper.json uses bg/fg/onWallAccent; also accept Material names.
    bg = c(("bg", "surface"), "#1e1e2e" if is_dark else "#eff1f5")
    fg = c(("fg", "on_surface"), "#cdd6f4" if is_dark else "#4c4f69")
    accent = c(("onWallAccent", "primary"), "#89b4fa" if is_dark else "#1e66f5")
    return f"""/* Generated by gtk-live-reload.py */
@define-color theme_bg_color {bg};
@define-color theme_fg_color {fg};
@define-color accent_color {accent};
:root {{
  --accent-bg-color: {accent};
  --window-bg-color: {bg};
  --window-fg-color: {fg};
}}
window, .background {{ background-color: {bg}; color: {fg}; }}
"""


def apply_css(cfg: GtkReloadConfig) -> None:
    if not cfg.palette_json:
        return
    palette = load_palette(cfg.palette_json)
    if not palette:
        return
    css = generate_gtk_css(palette, cfg.mode == "dark")
    if cfg.generate_gtk3_css:
        ensure_dir(GTK3_DIR)
        if not cfg.dry_run:
            write_if_changed(GTK3_CSS, css)
    if cfg.generate_gtk4_css:
        ensure_dir(GTK4_DIR)
        if not cfg.dry_run:
            write_if_changed(GTK4_CSS, css)


def diagnose() -> int:
    print("=== GTK Live Reload Diagnostics ===\n")
    print("--- Tools ---")
    for t in ("gsettings", "gdbus", "dconf", "matugen", "python3"):
        print(f"  {t:12} : {which(t) or 'MISSING'}")
    print("\n--- GSettings ---")
    for key in (COLOR_SCHEME_KEY, GTK_THEME_KEY, ICON_THEME_KEY, CURSOR_THEME_KEY, CURSOR_SIZE_KEY):
        print(f"  {key:20} = {gsettings_get(INTERFACE_SCHEMA, key)}")
    print("\n--- Portal ---")
    print(f"  reported = {portal_color_scheme()}")
    print("\n--- Files ---")
    for f in (GTK3_SETTINGS, GTK4_SETTINGS, GTK3_CSS, GTK4_CSS, DEFAULT_CONFIG):
        print(f"  {f}  [{'yes' if f.exists() else 'no'}]")
    return 0


def status() -> int:
    print(f"color-scheme : {gsettings_get(INTERFACE_SCHEMA, COLOR_SCHEME_KEY)}")
    print(f"gtk-theme    : {gsettings_get(INTERFACE_SCHEMA, GTK_THEME_KEY)}")
    print(f"icon-theme   : {gsettings_get(INTERFACE_SCHEMA, ICON_THEME_KEY)}")
    print(f"cursor-theme : {gsettings_get(INTERFACE_SCHEMA, CURSOR_THEME_KEY)} ({gsettings_get(INTERFACE_SCHEMA, CURSOR_SIZE_KEY)})")
    print(f"portal       : {portal_color_scheme()}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("command", nargs="?", default="apply",
                        choices=["apply", "gtk3", "gtk4", "portal", "icons", "cursor", "diagnose", "status", "css"])
    parser.add_argument("--mode", choices=["dark", "light", "default"])
    parser.add_argument("--config", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--verbose", "-v", action="store_true")
    parser.add_argument("--palette", type=Path)
    args = parser.parse_args()

    if args.verbose:
        log.setLevel(logging.DEBUG)

    global BACKUP_ENABLED
    cfg = GtkReloadConfig.load(args.config)
    BACKUP_ENABLED = cfg.backup_enabled
    if args.mode:
        cfg.mode = args.mode
    if args.dry_run:
        cfg.dry_run = True
    if args.palette:
        cfg.palette_json = args.palette

    if args.command == "diagnose":
        return diagnose()
    if args.command == "status":
        return status()

    log.info("Mode=%s  theme=%s  icon=%s  cursor=%s", cfg.mode, cfg.gtk_theme, cfg.icon_theme, cfg.cursor_theme)
    success = True
    if args.command in ("apply", "gtk3"):
        success = apply_gtk3(cfg) and success
    if args.command in ("apply", "gtk4"):
        success = apply_gtk4(cfg) and success
    if args.command in ("apply", "portal"):
        success = apply_portal(cfg) and success
    if args.command in ("apply", "icons"):
        success = apply_icons(cfg) and success
    if args.command in ("apply", "cursor"):
        success = apply_cursor(cfg) and success
    if args.command in ("apply", "css"):
        apply_css(cfg)

    if success:
        log.info("Completed successfully")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
