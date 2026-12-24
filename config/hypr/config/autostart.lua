-------------------
---- AUTOSTART ----
-------------------
-- Portable between Arch and NixOS: programs are found on PATH (plus ~/.local/bin),
-- and optional personal tools are skipped when they are not installed.
local path = 'export PATH="$HOME/.local/bin:$PATH"; '
local function run(cmd) hl.exec_cmd(path .. cmd) end

hl.on("hyprland.start", function()
  run("command -v sddm-wall-watch >/dev/null && exec sddm-wall-watch")
  -- xwww if you have it, otherwise awww (the one in nixpkgs)
  run('w=$(command -v xwww || command -v awww) || exit 0; "$w-daemon" & sleep 1; "$w" restore')
  run("bash ~/.config/hypr/Scripts/restart-swayosd.sh")
  run("hyprsunset")
  run("systemctl --user start hyprpolkitagent")
  run("systemctl --user is-active -q hypridle || pgrep -f '(^|/)hypridle( |$)' >/dev/null || exec hypridle")
  run("qs -c ~/.config/quickshell")
end)
