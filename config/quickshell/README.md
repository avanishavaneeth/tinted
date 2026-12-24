# Irodori quickshell

```
shell.qml        entry point: loads every panel (each behind a Settings switch)
core/            singletons: Motion (all animation), Preferences, Theme, Colors, Look, M3, BarSettings, ...
components/      reusable parts: Settings* controls, M3 buttons, RadialMenu, LineIcon, MorphReveal, ...
bar/             the bar (full + compact), weather
panels/          settings, clock drawer, quick menu, notifications, clipboard, power, wallpapers, ...
widgets/         desktop widgets (clock, music, calendar, weather card, ...)
focus/           Focus hub: Pomodoro, notes, files, stats, launcher
stage/           Stage Manager (untouched)
lock/            lock screen
scripts/         Python/bash helpers (modectl, prefsctl, themectl, ...)
assets/icons/    line icons for LineIcon (drop name.svg here, use name: "name")
tests/ tools/    unit tests, tools/check.py static checker
docs/            design + repair notes
*.json           runtime state (bar, preferences, mode-state); secrets.json is git-ignored
```

## Design system
Tokens live in `core/M3.qml` (`Appearance.qml` and `Look.qml` alias it); motion lives in `core/Motion.qml`.
See [docs/DESIGN-SYSTEM.md](docs/DESIGN-SYSTEM.md).

## Animation
UI transitions route through `core/Motion.qml`.
Use the semantic roles `Motion.hover/state/enter/exit/expand/collapse()`, `Motion.ms/panel/bar/widget(n)`,
`Motion.loop(n)` for ambient loops, `Motion.springK(kind)/springD(kind)` (`fast`, `default`, `gentle`) or `Motion.k/d`.
Shared roles are stretched for a calmer pace (`hover` 150, `state` 220, `enter` 300, `exit` 200,
`expand` 380, `collapse` 230 ms) and a fixed `calm: 0.8` factor slows everything ~25% more; `Motion.sCurve`
(`[0.65, 0, 0.35, 1]`) is the default symmetric ease-in-out, and `Motion.loop(n)` rounds to 50 ms steps so
ambient loops breathe evenly. Bar workspace indicators, the Clock Drawer hover selector and the
weather card all use `Motion.sCurve`. The bundled `bar.json` ships neutral dials (all speeds `1`).
Settings > Bar > Animation has presets, a fine-tune slider, per-area (panels / bar / widgets) dials and the reduced-motion switch.
Focus mode runs at 2.5x, Do Not Disturb at 0.85x, Reduce motion triples the speed and stops ambient loops.
`python3 tools/check.py` fails on any raw duration, unknown `Motion.*` member, or `Behavior on` a `readonly property` (which QML rejects at load time).

## Bar styles
Compact (`style: "island"`) is top/bottom only; Spacious (`style: "full"`) supports top/right/bottom/left.
Each keeps its own edge (`compactPosition` / `position`) and its own widget scales
(`cWsScale … cBatScale` / `wsScale … batScale`) in `bar.json`. Invalid Compact edges are auto-corrected on load
(`left` → `top`, `right` → `bottom`) by `core/BarPosition.js` and written back. DND and Focus always show the Compact bar.

- **Compact** shows the clock only (plus a battery alert when charging or critically low, and brief
  workspace/volume overlays on change). It has no weather. Hovering the bar while a player is
  actually playing reveals the current title, artist and player in a capsule immediately to the
  right of the clock; it follows track changes live while still hovered and hides on hover-out or pause.
- **Spacious** shows a live now-playing capsule whenever a player reports a track (paused tracks
  stay readable but dimmed; track changes replay a small fade/slide). Left/right bars show the
  music glyph only, and narrow screens hide the text capsule.
- **Workspaces** are dynamic: `core/Workspaces.js` lists every existing Hyprland workspace (no fixed
  count or cap), marks occupancy from real toplevels (empty workspaces stay visible, dimmed) and
  highlights the focused one. Every style except the tiny `dots` shows the workspace number centred inside
  its marker — rings/circles/squares/bubbles included — in a uniform slot that never shifts on focus.
  New/removed indicators animate in/out and the rest glide to their slot with `Motion.sCurve`.
- **Position changes** animate the single `barSurface` on x/y/width/height using `Motion` and retarget
  safely if triggered again mid-flight. A transparent companion layer surface reserves the bar strip
  for tiled windows. `Super + Shift + R` and `qs ipc call bar cycle` share one cycle path; `qs ipc
  call bar position <edge>` sets an edge (Compact clamps side edges via `BarPosition.js`).

## Clock Drawer

Seven sections in fixed order: **Calendar, Player, Clock, Screen Time, Profile, Weather, Workspaces**
(page indices 0–6, keys `1`–`7`, `qs ipc call clockdrawer page N`). `root.sections` in
`panels/ClockDrawer.qml` is the single list driving section titles, icons and the header selectors —
one capsule per section. The header is icon-only at rest (no title text): the active icon is accent-tinted,
and hovering any icon expands its capsule to reveal that section's label (Japanese when the drawer is in
Japanese mode). Five taps on the active icon still play the title easter egg. The header (selectors, timer
pill, close) is shared by every section; Workspaces keeps its compact 780 px strip and its page is the
original one from the upload (live window previews, the faded workspace number on each card, "Move here"
when dragging, no number badges). The Weather card shows its numbers with elided stats, a gentle
refresh/press response and a temperature that settles in with `Motion.sCurve`.
Other IPC: `clockdrawer toggle | open | close | toggleTimer`.

## Settings
The Settings menu (`panels/SettingsPanel.qml`) and its `Settings*` primitives are the original upload's
versions — the Settings rewrite and its GUIDE switch were reverted; the animation system is unchanged.
11 pages in 3 sidebar groups: Look (Appearance, Matugen, Transparency & Effects), Desktop (Bar, Weather,
Modes & panels) and System (Hyprland, Controls, Keybinds, Services, Display). Animation speed, per-area dials
and the reduced-motion switch live under Bar → Animation.

Add a Quickshell qmldir line when you add a component: `Name Name.qml` (`singleton Name Name.qml` for singletons).

## Desktop controls and repair notes
See [docs/KEYBINDINGS.md](docs/KEYBINDINGS.md) for shell shortcuts and the editable desktop-widget workflow.
