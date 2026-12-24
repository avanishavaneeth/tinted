------------------
---- MONITORS ----
------------------

-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- Laptop display: Left, horizontal
hl.monitor({
  output = "eDP-1",
  mode = "1366x768@60",
  position = "0x0",
  scale = 1,
})

-- External HDMI: Right, vertical
hl.monitor({
  output = "HDMI-A-1",
  mode = "1600x900@60",
  position = "1366x30",
  scale = 1,
  transform = 1,
})

-- Any other screen (new laptop, different port): use its preferred mode.
hl.monitor({
  output = "",
  mode = "preferred",
  position = "auto",
  scale = 1,
})
