# Irodori design system (as implemented)

This describes what is in the shell today. Style references only: Google Material 3
(tokens, tonal surfaces, emphasized motion) and Apple's restrained UI philosophy
(content first, few chrome lines, one clear accent). No Material library is installed;
everything is hand-written QML.

## 1. Tokens — `core/M3.qml`

`M3` is the single token layer. Every panel, widget and control reads colour, type,
shape, spacing and elevation from it instead of hard-coding values.

| Group | Members (examples) | Notes |
|---|---|---|
| Colour | `primary`, `onPrimary`, `surface`, `surfaceContainer*`, `surfaceVariantText`, `outlineVariant`, `error` | Filled from the active Matugen palette (`Colors.qml`) or the Custom palette |
| Type | `font`, `labelSize`, `bodySize`, `titleSize`, `headlineSize` | One font family + a small size ramp |
| Shape | `radiusSm`, `radiusMd`, `radiusLg`, `radiusFull` | Follow the same shape scale as `Theme.shapeScales` |
| Space | `space1` … | 4 px based |
| Elevation | shadow tokens used by `Surface` / `G2Border` | Rendered via MultiEffect where enabled |

Compatibility layers: `core/Appearance.qml` and `core/Look.qml` are thin aliases over
`M3`; older code that still asks `Appearance.*` or `Look.*` keeps working and resolves
to the same values. `core/Config.qml` was unused and has been removed (and dropped from
`core/qmldir`).

## 2. Motion — `core/Motion.qml`

Every duration and spring in the shell goes through `Motion`; `tools/check.py` fails on
any raw numeric `duration:` and on any unknown `Motion.<member>`.

- Base durations: `Motion.ms(base)`, plus area dials `panel()`, `bar()`, `widget()`,
  `loop()` and `stagger()`.
- Roles (semantic, use these in new code; deliberately unhurried):
  - `hover()` (150 ms) / `state()` (220 ms) — small state changes (hover, press, toggle)
  - `enter()` (300 ms) / `exit()` (200 ms) — bar pills, chips, rows appearing and leaving
  - `expand()` (380 ms) / `collapse()` (230 ms) — panels, drawers and sheets opening and closing
- Curves: `Motion.emphasizedDecel`, `emphasizedAccel`, `decel`, `accel`,
  `standard`, `emphasized`, `spring` (cubic-bezier arrays for `Easing.BezierSpline`).
  `Motion.sCurve` (`[0.65, 0, 0.35, 1]`) is the default symmetric ease-in-out used by
  the bar workspace indicators, the Clock Drawer selector and workspace cards, and the
  weather card.
- Springs: `Motion.springK(kind)` / `Motion.springD(kind)` with kinds `fast`,
  `default`, `gentle`; `Motion.k()` / `Motion.d()` are the raw forms.
- `Motion.loop(n)` rounds ambient loop durations to 50 ms steps (minimum 50 ms) so long
  cycles breathe evenly.

Effective duration = base ÷ (global speed × mode × calm × area).

- `calm` is a fixed shell-wide 0.8 factor: every duration runs ~25% longer than its
  role base unless the speed dials compensate.

- Global speed `BarSettings.speed` (0.5–3×, Settings > Bar > Animation).
- Area multipliers `panelSpeed`, `barSpeed`, `widgetSpeed` (0.5–3×).
- Mode factor: Do Not Disturb 0.85×, Focus 2.5× (from `mode-state.json`).
- `Preferences.reducedMotion` triples the speed and stops ambient loops.

## 3. Preferences — `scripts/prefsctl.py` + `core/Preferences.qml`

`preferences.json` is written only by `prefsctl.py` (atomic write, key validation) and
read live by `Preferences`, which updates optimistically and reloads on file change.
Keys include `clock24h`, `panelOpacity`, `reducedMotion`, `notifyDnd`,
`borders`, `weather*`. Unknown keys are rejected.

## 4. Components

`components/` holds the shared controls, registered in `components/qmldir`:
`SettingsRow`, `SettingsGroup`, `SettingsPage`, `SettingsSwitch`, `SettingsSlider`,
`SettingsChip`, `SettingsField`, `SettingsStepper`, `M3Button`, `M3Card`,
`LineIcon`, `RadialMenu`, `MorphReveal`, `StateLayer`, `G2Border`, `G2ClipRect`,
`G2Rect`, `DotDigits`, `FocusButton`, `StyledText`.

## 5. Bar

`core/BarSettings.qml` (persisted `bar.json`) and `core/BarPosition.js` define two
independent styles that share one file:

| | Compact (`style: "island"`) | Spacious (`style: "full"`) |
|---|---|---|
| Edges | `top`, `bottom` only | `top`, `right`, `bottom`, `left` |
| Position key | `compactPosition` | `position` |
| Widget scales | `cWsScale` … `cBatScale` | `wsScale` … `batScale` |

- Switching style never moves the other one; each keeps its own edge and sizes.
- Do Not Disturb and Focus show the Compact bar regardless of the saved style.
- `BarSettings.compact` says which bar is on screen, `activePosition` is the edge in
  use. Left/right are only ever valid for the Spacious bar.
- `BarPosition.js`: `isFull`, `isCompact`, `compactEdge` (illegal Compact edge →
  nearest horizontal one: `left` → `top`, `right` → `bottom`, anything else → `top`),
  `fullEdge` (unknown → `top`), `next` (Compact toggles top↔bottom; Spacious walks
  top → right → bottom → left → top), `sanitize` (returns `{full, compact, changed}`).
- On load `BarSettings._sanitize()` runs `sanitize()` against the raw file text. A
  missing `compactPosition` is migrated from the old shared `position`; any invalid
  value is corrected. If anything changed, `bar.json` is written back once.
- `bar/Bar.qml` lays out both orientations (`vert` only for Spacious left/right) and
  animates scale/opacity changes via Motion. `BarSettings.cyclePosition()` (used by the
  `bar cycle` IPC and `Super + Shift + R`) steps through `BP.next`; `bar position <edge>`
  calls `BarSettings.setPosition`, which clamps Compact edges.
- The visible bar is one `barSurface` inside a fullscreen, input-masked layer window
  (`mask: Region { item: barSurface }`, `ExclusionMode.Ignore`). Its `x/y/width/height`
  have `Motion.bar(420)` + `Motion.emphasized` behaviours, so position changes glide as
  one element and retarget safely if interrupted. A transparent sibling window with an
  empty mask (`quickshell:bar-exclusion`) reserves the 42 px strip on the active edge.
- **Compact** is top/bottom only and shows the clock (with transient workspace/volume
  overlays and a charging/low battery alert). It never shows weather. Music appears only
  in the `compactMusic` capsule anchored immediately right of `clockPill`, gated by
  `compactMusicReveal = island && !timeOnly && musicPlaying && barHovered`; the clock does
  not move. Title/artist/player bind to the live MPRIS player and a track change replays
  `cmSwap` while hovered, with no polling timers.
- **Spacious** keeps a live now-playing button visible whenever a track is reported
  (paused tracks dimmed, track changes replay a fade/slide); vertical bars show the music
  glyph only, and `narrow` screens (< 1300 px) hide the text capsule.
- **Workspaces** (`core/Workspaces.js`): `list(workspaces, occupied, focusedId)` returns
  every existing regular workspace sorted by id (no fixed count or cap), flags occupancy
  from toplevels and focus from the focused workspace, ignores special/negative ids and
  includes a missing focused workspace. Empty workspaces stay visible at 0.45 opacity.
  `bar/Bar.qml` builds `wsModel` from `Hyprland.workspaces.values`, `Hyprland.toplevels`
  and `Hyprland.focusedWorkspace`, renders it with `ListView` delegates and animates
  add/remove/displaced changes using Motion roles.

## 6. Settings

`panels/SettingsPanel.qml` and the `Settings*` primitives are the original upload's
versions (the M3/GUIDE rewrite of the Settings menu was reverted). One `pages` array of
`{ id, label, glyph, group, sub, words }` entries drives the sidebar groups, search and
page titles; pages are switched by index and the page body is chosen with `pageIs("id")`.

11 pages in 3 groups: Look (Appearance, Matugen, Transparency & Effects), Desktop
(Bar, Weather, Modes & panels) and System (Hyprland, Controls, Keybinds, Services,
Display). Bar → Animation holds the global speed, per-area dials and the reduced-motion
switch.
