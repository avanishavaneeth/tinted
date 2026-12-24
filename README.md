<div align="center">
  <img src="assets/logo.svg" width="140" alt="Tinted logo">
  <h1>Tinted</h1>
  <p><b>A NixOS desktop that takes its colours from your wallpaper.</b></p>
  <p>NixOS · Hyprland · Quickshell · Home Manager · Matugen</p>
</div>

<p align="center">
  <img alt="NixOS" src="https://img.shields.io/badge/NixOS-5277C3?logo=nixos&logoColor=white">
  <img alt="Hyprland" src="https://img.shields.io/badge/Hyprland-00B0FF?logo=hyprland&logoColor=white">
  <img alt="Home Manager" src="https://img.shields.io/badge/Home%20Manager-enabled-7EBAE4">
</p>

---

## ✨ Features

| | |
|---|---|
| 🎨 **One palette everywhere** | Matugen colours the shell, terminal, GTK, Qt and Spotify from your wallpaper. |
| 🔄 **Live reload** | Open GTK apps repaint the moment the wallpaper changes. |
| 🧩 **Quiet widgets** | They appear at the screen edges only when nothing is open. |
| 📦 **One flake** | The whole system — OS *and* dotfiles — is described in this repo. |

## 🗂️ Layout

| Path | Contents |
|---|---|
| `flake.nix` | Entry point; builds the system `tint` |
| `nixos/` | System config, hardware config, GTK live-reload module |
| `home.nix` | Home Manager: links `config/` back into `~/.config` |
| `config/` | Dotfiles — the actual source of truth |
| `install.sh` | Fallback installer for non-NixOS machines (e.g. Arch) |
| `sync.sh` | Saves your current dotfiles to GitHub (non-NixOS only) |

> On NixOS, `home.nix` keeps `~/.config/<app>` symlinked straight into `config/<app>`,
> so there's nothing to copy or sync — editing one *is* editing the other.

## 🚀 Install on a new machine

1. Install NixOS with the username `mello` (or change `user` in `nixos/configuration.nix`
   **and** `home.username`/`home.homeDirectory` in `home.nix`).
2. Clone and build:

```sh
nix-shell -p git
git clone https://github.com/avanishavaneeth/tinted.git
cd tinted
cp /etc/nixos/hardware-configuration.nix nixos/
git add -A
sudo nixos-rebuild boot --flake .#tint
reboot
```

Set `system.stateVersion` to the value the new installer wrote, and check the boot
loader lines match that machine.

Spotify setup is in [SPICETIFY.md](SPICETIFY.md).

3. Add wallpapers to `~/Pictures/wallpapers`, press <kbd>Super</kbd>+<kbd>W</kbd>,
   then run `./spotify-setup.sh`.

## ⌨️ Keys

| Keys | Action |
|---|---|
| <kbd>Super</kbd>+<kbd>W</kbd> | Wallpaper picker |
| <kbd>Super</kbd>+<kbd>E</kbd> | Yazi |
| <kbd>Super</kbd>+<kbd>Y</kbd> | KDE Connect panel |
| <kbd>Super</kbd>+<kbd>,</kbd> | Settings |
| <kbd>Super</kbd>+<kbd>I</kbd> | Lock |

## 🔁 Daily use

```sh
sudo nixos-rebuild switch --flake ~/tinted#tint   # apply system + Home Manager changes
cd ~/tinted && git add -A && git commit -m "..." && git push   # save to GitHub
```

That one rebuild command is now the *only* step — it applies system changes
**and** relinks your dotfiles through Home Manager in one go.

## ⏪ Generations & rollback

Two separate things get versioned every time you rebuild:

| | Keeps | Rolls back with |
|---|---|---|
| **System** (the boot menu) | newest 3 | pick an older "Tinted *N* generation" entry at boot |
| **Home Manager** (your dotfiles link set) | newest 5 | `home-manager generations` then `home-manager switch --switch-generation <N>` |

Both are trimmed **automatically** on every `nixos-rebuild switch` — nothing to
remember. If a rebuild ever breaks something, just reboot and pick the previous
entry in the boot menu, or run:

```sh
home-manager generations          # list them
home-manager switch --switch-generation <N>   # go back to one
```

To actually free the disk space old generations were using (they still sit in
the Nix store until you do this):

```sh
sudo nix-collect-garbage -d
```

## 🎵 Spotify and Spicetify

The packages are already in the NixOS config. After installing Tinted:

1. Pick a wallpaper with <kbd>Super</kbd>+<kbd>W</kbd>.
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

## 📚 Learning resources

Things that helped while building this:

- [Vimjoyer's Nix Map](https://vimjoyer.com/nixmap/#route=nixos&attribute-sets) — a visual route through the Nix/NixOS ecosystem, attribute sets included
- [Home Manager manual](https://nix-community.github.io/home-manager/)
- [Home Manager options search](https://home-manager-options.extranix.com/)
- [NixOS and Flakes book](https://nixos-and-flakes.thiscute.world/)
- [Official NixOS wiki — Flakes](https://wiki.nixos.org/wiki/Flakes)
- [Nix language basics](https://nix.dev/tutorials/nix-language)
- [Nix package search](https://search.nixos.org/packages)
- [Hyprland on NixOS](https://wiki.hyprland.org/Nix/)
- [Matugen](https://github.com/InioX/matugen)
- [Quickshell](https://quickshell.org/)
