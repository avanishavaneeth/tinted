{ config, lib, ... }:

# Tinted: Home Manager config.
# This replaces install.sh / sync.sh with one command:
#   sudo nixos-rebuild switch --flake ~/tinted#tint
#
# Every ~/.config/<app> link below points straight at this repo
# (via mkOutOfStoreSymlink), not into the read-only Nix store.
# That matters because matugen rewrites colors.conf / theme.json
# whenever the wallpaper changes, and quickshell writes its own
# state (bar.json, settings.json, focus stats) at runtime. A plain
# Home Manager file copy would make all of that read-only and
# silently break live reload. A symlink back to the repo keeps
# everything writable exactly like it is today, just managed
# declaratively instead of by install.sh.

let
  repo = "${config.home.homeDirectory}/tinted";
  link = name: config.lib.file.mkOutOfStoreSymlink "${repo}/config/${name}";
in
{
  home.username = "mello";
  home.homeDirectory = "/home/mello";
  home.stateVersion = "26.11"; # do not change on an installed system

  home.file = {
    ".config/fish".source = link "fish";
    ".config/kitty".source = link "kitty";
    ".config/hypr".source = link "hypr";
    ".config/rofi".source = link "rofi";
    ".config/cava".source = link "cava";
    ".config/fastfetch".source = link "fastfetch";
    ".config/matugen".source = link "matugen";
    ".config/quickshell".source = link "quickshell";
    ".config/gtk-3.0".source = link "gtk-3.0";
    ".config/gtk-4.0".source = link "gtk-4.0";
    ".config/qt5ct".source = link "qt5ct";
    ".config/qt6ct".source = link "qt6ct";
    ".config/swayosd".source = link "swayosd";
    ".config/Kvantum".source = link "Kvantum";
  };

  programs.fish.enable = true;
  programs.home-manager.enable = true;

  # Keep only the 5 newest Home Manager generations. Runs on every
  # switch, so there is nothing to remember: old ones are trimmed
  # automatically, the same way the boot menu is capped to 3 system
  # generations in nixos/configuration.nix.
  home.activation.trimGenerations = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD /run/current-system/sw/bin/nix-env --delete-generations +5 \
      --profile /nix/var/nix/profiles/per-user/mello/home-manager || true
  '';
}
