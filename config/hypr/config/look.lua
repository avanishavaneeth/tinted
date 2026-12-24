-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Refer to https://wiki.hypr.land/Configuring/Basics/Variables/
hl.config({
  general = {
    gaps_in = 1,
    gaps_out = 3,
    border_size = 0,

    col = {
      active_border = active,
      inactive_border = inactive,
    },

    -- Set to true to enable resizing windows by clicking and dragging on borders
    resize_on_border = true,

    -- Please see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Tearing/ before you turn this on
    allow_tearing = true,

    layout = "dwindle",
  },

  decoration = {
    rounding = 10,
    rounding_power = 5,

    -- Window opacity. These are the only opacity values: the Settings sliders
    -- (Active / Inactive opacity) write to settings.lua and must not be
    -- overridden by a window rule.
    active_opacity = 0.9,
    inactive_opacity = 0.9,

    -- Soft downward shadow on the focused window only; no coloured halo.
    shadow = {
      enabled = true,
      range = 28,
      render_power = 3,
      sharp = false,
      color = "rgba(00000073)",
      color_inactive = "rgba(00000000)",
      offset = { 0, 10 },
      scale = 1.0,
    },

    -- Single source of truth for blur. Non-xray, so panels sample the real
    -- desktop behind them. The Settings blur controls write over these.
    blur = {
      enabled = true,
      size = 8,
      passes = 3,
      ignore_opacity = true,
      new_optimizations = true,
      xray = false,
      noise = 0.0117,
      contrast = 0.90,
      brightness = 1.0,
      vibrancy = 0.1696,
    },
  },

  animations = {
    enabled = true,
  },
})

hl.curve("smooth", { type = "bezier", points = { { 0.22, 1 }, { 0.1, 1.1 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0.85 }, { 0.25, 1.0 } } })
hl.curve("overshot", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.08 } } })
hl.curve("linearish", { type = "bezier", points = { { 0.3, 0.0 }, { 0.7, 1.0 } } })
hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })

-- WINDOWS
hl.animation({ leaf = "windows", enabled = true, speed = 4, bezier = "smooth", style = "popin 95%" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 4, bezier = "smooth", style = "popin 85%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "quick", style = "popin 90%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "quick" })

-- WORKSPACES
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "smooth", style = "slidefade 20%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 6, bezier = "smooth", style = "slidefadevert 5%" })

-- LAYERS
hl.animation({ leaf = "layers", enabled = true, speed = 3, bezier = "quick", style = "fade" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 3, bezier = "quick", style = "popin 95%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 3, bezier = "quick", style = "popin 95%" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 3, bezier = "linearish" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 3, bezier = "linearish" })

-- FADE
hl.animation({ leaf = "fade", enabled = true, speed = 4, bezier = "smooth" })
-- See https://wiki.hypr.land/Configuring/Layouts/Dwindle-Layout/ for more

hl.config({
  dwindle = {
    preserve_split = true, -- You probably want this
  },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Master-Layout/ for more
hl.config({
  master = {
    new_status = "master",
  },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/ for more
hl.config({
  scrolling = {
    fullscreen_on_one_column = true,
  },
})

-- Blur for Quickshell surfaces. Explicit list on purpose: quickshell:stage
-- (Stage Manager) must never be blurred.
hl.layer_rule({
  match = { namespace = "^quickshell:(bar|clipboard|clockdrawer|connection|desktopwidgets|focushub|musicwidget|quickmenu|notification-popups|notifications|powermenu|settings|shapedrawer|wallpaper)$" },
  blur = true,
  ignore_alpha = 0.18,
  xray = false,
})
