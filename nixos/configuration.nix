{ config, lib, pkgs, ... }:

# Tinted: NixOS configuration
# Rebuild:  sudo nixos-rebuild switch --flake ~/tinted#tint
#
# 1. Basics        4. Desktop         7. Packages
# # 2. Boot          5. Services       8. Fonts
# # 3. User          6. Environment   
let
  user = "mello";

  python = pkgs.python3.withPackages (p: [
    p.obsws-python
    p.pyfiglet
  ]);

  gtk-live-css = pkgs.callPackage ./gtk-live-css { };
in
{
  imports = [ ./hardware-configuration.nix ];

  ##########  1. Basics  ##########

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  system.stateVersion = "26.11"; # do not change on an installed system

  time.timeZone = "Asia/Kolkata";
  i18n.defaultLocale = "en_US.UTF-8";

  networking.hostName = "404";
  networking.networkmanager.enable = true;

  ##########  2. Boot  ##########

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 3; # keep the 3 newest generations
  boot.loader.efi.canTouchEfiVariables = true;

  # Name the boot menu entries "Tinted <number> generation"
  boot.loader.systemd-boot.extraInstallCommands = ''
    entries="${config.boot.loader.efi.efiSysMountPoint}/loader/entries"

    for f in "$entries"/nixos-*.conf; do
      [ -e "$f" ] || continue
      gen="$(${pkgs.gnused}/bin/sed -n 's/^version Generation \([0-9]\+\).*/\1/p' "$f")"
      if [ -n "$gen" ]; then
        ${pkgs.gnused}/bin/sed -i "s/^title .*/title Tinted $gen generation/" "$f"
      else
        ${pkgs.gnused}/bin/sed -i "s/^title .*/title Tinted/" "$f"
      fi
    done
  '';

  ##########  3. User and login  ##########

  users.users.${user} = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [ "wheel" "video" "input" "networkmanager" ];
  };

  # Log in on the first console without a password, then start Hyprland
  services.getty.autologinUser = user;
  programs.fish.enable = true;
  programs.fish.loginShellInit = ''
    if test (tty) = /dev/tty1
      exec start-hyprland
    end
  '';

  ##########  4. Desktop  ##########

  programs.hyprland.enable = true;
  programs.hyprlock.enable = true;
  programs.kdeconnect.enable = true;
  programs.nix-ld.enable = true;
  programs.obs-studio ={
    enable = true;
    plugins = with pkgs.obs-studio-plugins; [
      wlrobs
      obs-pipewire-audio-capture
      obs-vkcapture
    ];
  };

  programs.dconf = {
    enable = true;
    profiles.user.databases = [
      {
        settings."org/gnome/desktop/interface" = {
          color-scheme = "prefer-dark";
        };
      }
    ];
  };

  xdg.portal = {
    enable = true;
    config.common.default = "*";
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
  };

  ##########  5. Hardware and services  ##########

  hardware.bluetooth.enable = true;
  security.rtkit.enable = true;
  security.polkit.enable = true;
  security.pam.services.quickshell-lock = { }; # Quickshell lock screen

  systemd.packages = [ pkgs.hyprpolkitagent ];

  services = {
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };

    upower.enable = true;
    power-profiles-daemon.enable = true;
    gvfs.enable = true;
    flatpak.enable = true; # needed for Spotify, see section 7

    # Swap Caps Lock and Esc
    keyd = {
      enable = true;
      keyboards.default = {
        ids = [ "*" ];
        settings.main = {
          capslock = "esc";
          esc = "capslock";
        };
      };
    };

    udev.packages = [
      pkgs.swayosd
      pkgs.brightnessctl
    ];
  };

  ##########  6. Environment  ##########

  environment.sessionVariables = {
    RICE_PAM_SERVICE = "quickshell-lock";
    RICE_SOUNDS = "/run/current-system/sw/share/sounds";

    # Lets gsettings work, so themes and icons can reload
    XDG_DATA_DIRS = [
      "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
      "${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}"
    ];

    # Open GTK apps pick up new colours
    GIO_EXTRA_MODULES = [ "${gtk-live-css}/lib/gio/modules" ];
  };

  environment.pathsToLink = [
    "/share/sounds"
    "/share/themes"
    "/share/icons"
  ];

  ##########  7. Packages  ##########
  nixpkgs.config.allowUnfreePredicate = p:
    builtins.elem (lib.getName p) [ "apple_cursor" "obsidian" ];

  environment.systemPackages = with pkgs; [
    # Shell, theming, wallpaper
    quickshell matugen awww mpvpaper python
    hypridle hyprsunset hyprpolkitagent swayosd

    # Tools used by scripts
    jq socat curl ffmpeg imagemagick libnotify procps pciutils usbutils
    zenity xdg-utils grim slurp wl-clipboard cliphist playerctl brightnessctl

    # Themes, icons, cursors, sounds
    glib gsettings-desktop-schemas gtk3
    qt6Packages.qt6ct libsForQt5.qt5ct
    qt6Packages.qtstyleplugin-kvantum qt6.qtimageformats
    adw-gtk3 adwaita-icon-theme papirus-icon-theme
    apple-cursor catppuccin-cursors.mochaSapphire sound-theme-freedesktop
    nixos-icons

    # Applications
    kitty rofi nautilus yazi neovim btop cava lsd starship pokemon-colorscripts
    fastfetch spicetify-cli obsidian

    # Development
    git gh lazygit gcc gnumake unzip nodejs ripgrep fd
  ];

  ##########  8. Fonts  ##########

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    jetbrains-mono
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
  ];
}
