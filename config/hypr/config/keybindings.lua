---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
local browser = "zen-beta"
local terminal = "kitty"
local fileManager = "kitty -e yazi"
local fileManager1 = "nautilus"
local launcher = "bash ~/.config/hypr/Scripts/launcher.sh"
local menu = launcher .. " drun" -- Rofi normally, the Focus launcher in Focus mode
local runner = launcher .. " run"
local search = launcher .. " search"
local music = "spotify"
local network = "qs ipc call connectionpanel toggle"
local mus = "qs ipc call musicwidget toggle"
local matugen = "qs ipc call matugen toggle"
---------------------
----   GESTURE ------
---------------------

hl.gesture({
  fingers = 3,
  direction = "horizontal",
  action = "workspace",
})

hl.gesture({
  fingers = 3,
  direction = "down",
  action = "fullscreen",
})

hl.gesture({
  fingers = 4,
  direction = "pinch",
  action = "cursor_zoom",
  zoom_level = 1,
  mode = "live",
})

-- Example per-device config
hl.device({
  name = "epic-mouse-v1",
  sensitivity = -0.5,
})

---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER" -- Sets "Windows" key as main modifier
-- Example binds, see https://wiki.hypr.land/Configuring/Basics/Binds/ for more
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("qs ipc call powermenu toggle"))
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("qs ipc call clipboard toggle"))
hl.bind(mainMod .. " + Y", hl.dsp.exec_cmd("qs ipc call kdeconnect toggle"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd(network))
hl.bind("ALT + F4", hl.dsp.window.close())
hl.bind(mainMod .. " + F", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd(mus))
hl.bind(mainMod .. "+ SHIFT + M", hl.dsp.exec_cmd(music))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. "+ SHIFT + E", hl.dsp.exec_cmd(fileManager1))
hl.bind(mainMod .. "+ X", hl.dsp.exec_cmd("qs ipc call screenshot region"))
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. "+ SHIFT + SPACE", hl.dsp.exec_cmd(runner))
hl.bind(mainMod .. "+ ALT + SPACE", hl.dsp.exec_cmd(search))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("hyprctl reload"))
hl.bind(mainMod .. "+SHIFT+ R", hl.dsp.exec_cmd("qs ipc call bar cycle"))
hl.bind(mainMod .. "+ I", hl.dsp.exec_cmd("qs ipc call lock lock"))
hl.bind(mainMod .. "+ W", hl.dsp.exec_cmd("qs ipc call wallpaper toggle"))
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("qs ipc call notifications toggle"))
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd("qs ipc call clockdrawer toggle"))
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("qs ipc call desktopwidgets toggleEdit"))
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("qs ipc call desktopwidgets reset"))
hl.bind(mainMod .. "+ Z", hl.dsp.exec_cmd("qs ipc call settings toggle"))
-- SUPER + G: Do Not Disturb / Focus wheel (pick the active one again to go back to Default). SUPER + SHIFT + G: gamer / performance mode (below)
hl.bind(mainMod .. "+ G", hl.dsp.exec_cmd("qs ipc call mode dial"))
-- SUPER + B: Focus hub (Pomodoro timer, Obsidian notes, files, study stats). SUPER + SHIFT + B: start / pause the timer
-- SUPER + Escape: quick menu (radial shortcuts: files, search, Wi-Fi, panels, settings, power)
hl.bind(mainMod .. "+ Escape", hl.dsp.exec_cmd("qs ipc call quickmenu toggle"))
hl.bind(mainMod .. "+ B", hl.dsp.exec_cmd("qs ipc call focushub toggle"))
hl.bind(mainMod .. "+ SHIFT + B", hl.dsp.exec_cmd("qs ipc call focushub startstop"))
hl.bind(mainMod .. "+ U", hl.dsp.exec_cmd(matugen))
-- windows
hl.bind(mainMod .. "+ SHIFT + F", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + A", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + TAB",
  hl.dsp.exec_cmd([[qs ipc call "stage-$(hyprctl activeworkspace -j | jq -r .monitor)" reveal]]))
-- Move focus with mainMod + arrow keys + vi keys
hl.bind(mainMod .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down", hl.dsp.focus({ direction = "down" }))
hl.bind(mainMod .. " + SHIFT + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind(mainMod .. " + SHIFT + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + Down", hl.dsp.window.move({ direction = "d" }))
hl.bind(mainMod .. " + ALT + Left", hl.dsp.window.resize({ x = -50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + Right", hl.dsp.window.resize({ x = 50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + Up", hl.dsp.window.resize({ x = 0, y = -50, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + Down", hl.dsp.window.resize({ x = 0, y = 50, relative = true }), { repeating = true })
hl.bind(mainMod .. " + H", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + J", hl.dsp.focus({ direction = "down" }))
hl.bind(mainMod .. " + K", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + L", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.window.move({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + J", hl.dsp.window.move({ direction = "d" }))
hl.bind(mainMod .. " + SHIFT + K", hl.dsp.window.move({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.window.move({ direction = "r" }))
hl.bind(mainMod .. " + ALT + H", hl.dsp.window.resize({ x = -50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + L", hl.dsp.window.resize({ x = 50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + K", hl.dsp.window.resize({ x = 0, y = -50, relative = true }), { repeating = true })
hl.bind(mainMod .. " + ALT + J", hl.dsp.window.resize({ x = 0, y = 50, relative = true }), { repeating = true })

-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
  local key = i % 10 -- 10 maps to key 0
  hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
  hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + ALT + mouse_down", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + ALT+ mouse_up", hl.dsp.focus({ direction = "left" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind("ALT +  mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("ALT + mouse:273", hl.dsp.window.resize(), { mouse = true })
hl.bind(mainMod .. "+ mouse:273", hl.dsp.window.close(), { mouse = true })

-- Hardware controls. SwayOSD performs the change and displays the on-screen indicator;
-- each physical key is bound exactly once (the old wpctl/brightnessctl duplicates caused
-- double volume/brightness changes and competing microphone mute states).
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("swayosd-client --output-volume raise"),
  { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("swayosd-client --output-volume lower"),
  { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("swayosd-client --output-volume mute-toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("swayosd-client --brightness raise"),
  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("swayosd-client --brightness lower"),
  { locked = true, repeating = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

hl.bind(mainMod .. "+SHIFT+G", function()
  local game_mode = (hl.get_config("animations.enabled") == false)

  if game_mode then
    -- Turn Performance Mode OFF
    hl.exec_cmd("hyprctl reload")
    hl.exec_cmd("notify-send 'Performance Mode OFF' 'Normal desktop settings restored'")
    return
  end

  -- Turn Performance Mode ON
  hl.config({
    general = {
      gaps_in = 0,
      gaps_out = 0,
      border_size = 0,
    },

    animations = {
      enabled = false,
    },

    decoration = {
      shadow = { enabled = false },
      blur = { enabled = false },
      rounding = 0,
    }
  })

  hl.exec_cmd("notify-send 'Performance Mode ON' 'Animations, blur, shadows and gaps disabled'")
end)
local layouts = {
  "dwindle",
  "master",
  "scrolling",
  "monocle"
}
local layout_index = 1
hl.bind(mainMod .. " + CTRL + SPACE", function()
  layout_index = (layout_index % #layouts) + 1

  local selected_layout = layouts[layout_index]

  -- Apply the selected layout to every existing workspace
  local workspaces = hl.get_workspaces()

  for _, workspace in ipairs(workspaces) do
    if not workspace.special then
      hl.workspace_rule({
        workspace = workspace.addressable_name,
        layout = selected_layout
      })
    end
  end
end)
