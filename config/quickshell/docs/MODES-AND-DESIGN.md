# Modes and design language

## Design concept (distilled from the 8 reference images)
- Big soft radii (cards 32, inner 20, chips 14) and fully round pills. Fluid merged shapes, not boxes.
- One accent colour (the wallpaper accent). Everything else is tonal ink on the surface.
- Tiny tracked upper-case micro labels ("HUMIDITY", "FOCUS"), large light numerals.
- Selected = a light pill with dark text (the "THU" chip). Hover = petal grows.
- Radial menus: petal wheel (emotion-wheel reference) for power and mode; dial for Focus apps.
- Search = a pill with an accent ring (the "Ask" pill).
Tokens live in `Look.qml`; the petal wheel is `RadialMenu.qml`.

## Modes  (Super+G = Do Not Disturb / Focus wheel, pick the active one again to return to Default; Super+Shift+G = your gamer mode; or Settings > Shell > Mode)
| Mode | What changes |
|---|---|
| Default | Everyday desktop. Nothing overridden. Rofi works as before. |
| Do Not Disturb | Solid surfaces only (no blur, no glass highlights, no shadows, no borders), compact island bar, DND on, calmer animation, rounded gaps. |
| Focus | Bar and desktop widgets hidden, gaps and rounding 0, DND on, Rofi stopped. Super+Space (and the runner / search keys) open the Focus launcher: app dial + one search field that also searches the web (`g`, `yt`, `w`, `gh` prefixes; a URL opens directly). |

Modes are temporary overrides (`mode-state.json`), so switching back to Default restores your own settings.
Extra programs to stop in Focus: one name per line in `~/.config/quickshell/focus-stop.txt` (default: rofi). They are only stopped, never restarted or removed.
CLI: `python3 ~/.config/quickshell/scripts/modectl.py set dnd|focus|default|cycle|status` (`zen` still works as an old name).

## Quick menu (Super + middle click)
A radial dial of shortcuts: Files, Search, Wi-Fi, Focus, Panels, Capture, Settings, Power. Hover (or scroll, arrows, 1-8) to highlight one; a fan of actions appears on the right. Click an item to run its first action, or click a fanned action. It only launches things that already exist (Focus hub tabs, the app launcher, the Wi-Fi panel, panels, settings pages, power menu), so nothing in it needs its own setup. `qs ipc call quickmenu toggle` opens it from a terminal.

## Focus hub (Super+B)
Pomodoro timer, Obsidian notes, file search and study stats in one window: a pill rail on the left, a soft card on the right.
Super+Shift+B starts / pauses the timer from anywhere; `qs ipc call focushub tab timer|notes|files|stats` jumps to a page. Esc closes, Ctrl+1-4 switch pages, Ctrl+Space starts / pauses. The timer keeps running when the hub is closed.
| Page | What it does |
|---|---|
| Timer | Eight rounded petals (one per eighth of the stretch, shrinking as time passes) + digits. Presets 25/5, 50/10 and Flow (counts up, you stop it). Lengths are adjustable with the +/- steppers, a label is saved with each session, a desktop notification fires when a stretch ends, and the next one can start by itself. Every focus stretch of a minute or more is logged. |
| Notes | Type, press Ctrl+Enter: the note is appended as `- HH:MM text` to `<vault>/Irodori/YYYY-MM-DD.md`. "Open Obsidian" jumps to that note via an `obsidian://` link. |
| Files | One search pill: file names (and text inside with "In text") across your documents folders, plus the web (`g`, `yt`, `w`, `gh` prefixes, DuckDuckGo otherwise). Recent and Browse views. Only folders listed in `focus.json` and the vault can be browsed or opened. |
| Stats | Study today / 7 days / streak from the Pomodoro log, a bar per day, and Zen Browser time per site today. The coach raises today's study target when YouTube and social time passes your allowance. |
Settings live in `focus.json` (created on first use): `vault` (blank = detected from Obsidian), `notesFolder`, `documents`, `dailyGoalMinutes` (120), `entertainmentAllowanceMinutes` (60), `catchUpRatio` (0.5 extra study minute per extra entertainment minute), `maxTargetMinutes` (360), `studyLabels`.
Backend: `scripts/focusctl.py` (`python3 tests/test_focusctl.py` runs its tests). The old desktop Timer widget was removed; saved ones are ignored.
**Screen time is an estimate.** Zen's history stores when a page was opened, not how long you stayed, so each visit counts until the next one (capped at 10 min). Close enough to see a trend, not a stopwatch. For app-level time (not just the browser) the existing `screen-time.py` tracker is separate.

## Weather
`WeatherCard.qml` (clear-glass card: big temperature, hi/lo chips, 7-day strip with a light active-day pill, humidity / wind / rain / sun). Used in the clock drawer's Weather tab and as a new "Weather" desktop widget. Enable it in Settings > Weather.

## New / changed files
quickshell: Look.qml, RadialMenu.qml, ModeDial.qml, FocusLauncher.qml, WeatherCard.qml (new); PowerMenu, Preferences, Glass, Bar, shell, Weather, ClockDrawer, DesktopWidgets, SettingsPanel, scripts/modectl.py (changed).
hypr: Scripts/launcher.sh (new), config/keybindings.lua (changed).
Matugen: unchanged.

## Not verified (Quick menu, petal timer, weather presets)
Same caveat as the Focus hub: written and brace-checked, not run. The weather card glass is a layered sheen, not true refraction: bending the wallpaper behind a panel needs a compiled shader (.qsb), which could not be built here. Weather ships preset to Kochi (9.93, 76.27), Celsius, Open-Meteo (no API key needed).

## Not verified (Focus hub)
No Quickshell or Qt is installed where this was built, so none of the Focus hub QML was run or rendered: it was brace-checked only. Expect to fix small things on first launch (check `qs log`). The Python backend is tested (5 tests, fake vault / documents / Zen history). Obsidian open, `notify-send` and the real `places.sqlite` lookup were not exercised.

## Not verified
Rendered offscreen: petal wheel and weather card. Everything else was syntax/brace checked only; I could not run real Quickshell or Hyprland here. The `pkill` path in Focus mode was not exercised.
