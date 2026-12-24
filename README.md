<div align="center">
  <img src="assets/logo.svg" width="140" alt="Tinted logo">
  <h1>Tinted</h1>
  <p><b>A NixOS desktop that takes its colours from your wallpaper.</b></p>
  <p>NixOS · Hyprland · Quickshell · Matugen</p>
</div>

---

## Features

- **One palette everywhere:** Matugen colours the shell, terminal, GTK, Qt and Spotify.
- **Live reload:** open GTK apps repaint when the wallpaper changes.
- **Quiet widgets:** they appear at the screen edges only when nothing is open.
- **One flake:** the whole system is described in this repo.

## Layout

| Path | Contents |
|---|---|
| `flake.nix` | Entry point; builds the system `tint` |
| `nixos/` | System config, hardware config, GTK live-reload module |
| `config/` | Dotfiles that go into `~/.config` |
| `install.sh` | Copies the dotfiles into place |
| `sync.sh` | Saves your current dotfiles to GitHub |

## Install on a new machine

1. Install NixOS with the username `mello` (or change `user` in `nixos/configuration.nix`).
2. Clone and build:

```sh
nix-shell -p git
git clone https://github.com/avanishavaneeth/tinted.git
cd tinted
cp /etc/nixos/hardware-configuration.nix nixos/
git add -A
sudo nixos-rebuild boot --flake .#tint
./install.sh
reboot
```

Set `system.stateVersion` to the value the new installer wrote, and check the boot loader lines match that machine.

Spotify setup is in [SPICETIFY.md](SPICETIFY.md).

3. Add wallpapers to `~/Pictures/wallpapers`, press <kbd>Super</kbd>+<kbd>W</kbd>, then run `./spotify-setup.sh`.

## Keys

| Keys | Action |
|---|---|
| <kbd>Super</kbd>+<kbd>W</kbd> | Wallpaper picker |
| <kbd>Super</kbd>+<kbd>E</kbd> | Yazi |
| <kbd>Super</kbd>+<kbd>Y</kbd> | KDE Connect panel |
| <kbd>Super</kbd>+<kbd>,</kbd> | Settings |
| <kbd>Super</kbd>+<kbd>I</kbd> | Lock |

## Daily use

```sh
sudo nixos-rebuild switch --flake ~/tinted#tint   # apply system changes
~/tinted/sync.sh "what changed"                   # save to GitHub
```

## Spotify and Spicetify

The packages are already in the NixOS config. After installing Tinted:

1. Pick a wallpaper with Super+W.
2. Run `./spotify-setup.sh` to install Spotify.
3. Open Spotify, log in, wait a minute, then close it.
4. Run `./spotify-setup.sh` again to apply the theme.

Optional Marketplace:

```sh
curl -fsSL https://raw.githubusercontent.com/spicetify/marketplace/main/resources/install.sh | sh
```

To get your wallpaper colours back after installing it:

```sh
spicetify config current_theme Matugen color_scheme matugen
spicetify apply
```
