# Irodori keyboard map

`Super` is the Windows/Super key. The keymap is in `hypr/config/keybindings.lua`.

## Shell and applications

| Shortcut | Action |
|---|---|
| `Super + T` | Open terminal |
| `Super + F` | Open browser |
| `Super + E` / `Super + Shift + E` | Open Yazi / Nautilus |
| `Super + M` / `Super + Shift + M` | Toggle music widget / launch Spotify |
| `Super + Space` | Application launcher |
| `Super + Shift + Space` | Command runner |
| `Super + Alt + Space` | Search |
| `Super + P` | Power menu |
| `Super + C` | Clipboard |
| `Super + N` | Network and connections |
| `Super + X` | Region screenshot |
| `Super + I` | Lock screen |

## Irodori panels and modes

| Shortcut | Action |
|---|---|
| `Super + Q` | Clock drawer |
| `Super + W` | Wallpaper picker |
| `Super + D` | Notifications |
| `Super + Z` | Settings |
| `Super + V` | Desktop widget edit mode |
| `Super + Shift + V` | Two-step confirmation to remove all desktop widgets |
| `Super + G` | Mode dial (Default / DND / Focus) |
| `Super + Shift + G` | Toggle performance mode |
| `Super + B` | Focus hub |
| `Super + Shift + B` | Start / pause Focus timer |
| `Super + Escape` | Quick menu |

Clock drawer IPC: `qs ipc call clockdrawer toggle | open | close | page <0-6> | toggleTimer`.
Pages: 0 Calendar, 1 Player, 2 Clock, 3 Screen Time, 4 Profile, 5 Weather, 6 Workspaces
(keys `1`–`7` inside the drawer use the same order).
| `Super + Tab` | Reveal Stage Manager |
| `Super + R` | Reload Hyprland configuration |
| `Super + Shift + R` | Cycle bar position (`qs ipc call bar cycle`) |
| `Super + Ctrl + Space` | Cycle workspace layout |

The bar shortcut runs `qs ipc call bar cycle`. The `bar` IPC also exposes
`qs ipc call bar position top|bottom|left|right`. `core/BarPosition.js` keeps the Compact
bar on top/bottom only (side values are auto-corrected), cycles Spacious clockwise
(`top → right → bottom → left → top`) and flips Compact `top ↔ bottom`.

## Window management

`Super + Arrow` or `Super + H/J/K/L` moves focus. Add `Shift` to move the window, or `Alt` to resize it. `Super + 1…0` switches to workspaces 1…10; add `Shift` to move the active window there. `Super + Shift + F` toggles floating, `Super + Alt + F` toggles fullscreen, and `Alt + F4` closes the active window.

`Super + scroll` moves between workspaces. `Alt + left-drag` moves a window and `Alt + right-drag` resizes it. `Super + right-click` closes a window.

## Hardware keys

Volume, microphone mute, brightness and media keys are each bound once. SwayOSD handles volume/brightness feedback; `playerctl` handles next/previous track. This avoids the previous double-action volume and brightness bindings.

## Desktop widgets

Open edit mode with `Super + V`. Drag a widget chip from the bottom tray onto the desktop, drag a card to reposition it, and use its resize handle to change its size. Use the card's remove control to delete one widget. The tray scrolls horizontally with the mouse wheel or touchpad when the catalog is wider than the screen. `Done` exits edit mode. `Remove all` and the `Super + Shift + V` reset IPC both require a second confirmation before clearing the saved layout.

The catalog includes Clock, Calendar, System, Media, Battery, Photo, Stopwatch, World, Date, Notes, Year, Weather, Pomodoro and Dock. Layouts are saved in `desktop-widgets.json`.

## Conflict audit

The static keymap declarations and the generated 1–10 workspace shortcuts are checked by `tests/test_keybindings.py`. This catches duplicate combinations in this file; it cannot identify conflicts with application-local shortcuts, other sourced Hyprland files, or hardware firmware.
