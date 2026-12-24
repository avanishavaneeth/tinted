{ config, lib, pkgs, ... }:

let
  user = "mello";

  python = pkgs.python3.withPackages (p: [
    p.obsws-python
    p.pyfiglet
  ]);

  gtk-live-css = pkgs.callPackage ./gtk-live-css { };
in
{
  imports = [
    ./hardware-configuration.nix
  ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 3; # Keeps only the 3 newest generations
  boot.loader.efi.canTouchEfiVariables = true;

  # Rename hashed systemd-boot entries (nixos-*.conf) to "Tinted <gen> generation"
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

  networking.hostName = "404";
  networking.networkmanager.enable = true;

  time.timeZone = "Asia/Kolkata";
  i18n.defaultLocale = "en_US.UTF-8";
  system.stateVersion = "26.11";

  programs.hyprland.enable = true;
  programs.hyprlock.enable = true;
  programs.fish.enable = true;
  programs.fish.loginShellInit = ''
    if test (tty) = /dev/tty1
      exec Hyprland
    end
  '';
  programs.kdeconnect.enable = true;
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
  programs.nix-ld.enable = true;

  users.users.${user} = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [ "wheel" "video" "input" "networkmanager" ];
  };

  # Log in to the first virtual console without a password.
  services.getty.autologinUser = user;

  hardware.bluetooth.enable = true;
  security.rtkit.enable = true;
  security.polkit.enable = true;

  services = {
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };

    upower.enable = true;
    power-profiles-daemon.enable = true;
    gvfs.enable = true;
    flatpak.enable = true; # Spotify comes from Flatpak so Spicetify can change it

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

  xdg.portal = {
    enable = true;
    config.common.default = "*";
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
  };

  # Quickshell lock screen.
  security.pam.services.quickshell-lock = { };

  environment.sessionVariables = {
    RICE_PAM_SERVICE = "quickshell-lock";
    XDG_DATA_DIRS = [
      "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
      "${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}"
    ];
    RICE_SOUNDS = "/run/current-system/sw/share/sounds";
    # Open GTK apps pick up new colours
    GIO_EXTRA_MODULES = [ "${gtk-live-css}/lib/gio/modules" ];
  };

  environment.pathsToLink = [
    "/share/sounds"
    "/share/themes"
    "/share/icons"
  ];

  systemd.packages = [
    pkgs.hyprpolkitagent
  ];

  environment.systemPackages = with pkgs; [
    # Shell, theming, wallpaper
    quickshell matugen awww mpvpaper python
    hypridle hyprsunset hyprpolkitagent swayosd

    # Tools used by scripts
    jq socat curl ffmpeg imagemagick libnotify procps pciutils usbutils
    zenity xdg-utils grim slurp wl-clipboard cliphist playerctl brightnessctl gh

    # Desktop settings and themes
    glib gsettings-desktop-schemas gtk3
    qt6Packages.qt6ct libsForQt5.qt5ct
    qt6Packages.qtstyleplugin-kvantum qt6.qtimageformats
    adw-gtk3 adwaita-icon-theme papirus-icon-theme
    apple-cursor catppuccin-cursors.mochaSapphire sound-theme-freedesktop
    nixos-icons

    # Applications
    kitty rofi nautilus yazi neovim btop cava lsd starship pokemon-colorscripts
    fastfetch spicetify-cli git gcc gnumake unzip nodejs ripgrep fd lazygit
  ];

  nixpkgs.config.allowUnfreePredicate = p:
    builtins.elem (lib.getName p) [ "apple_cursor" ];

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    jetbrains-mono
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
  ];
}
