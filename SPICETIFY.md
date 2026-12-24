# Spicetify and Marketplace on NixOS (fish shell)

Needs `spicetify-cli` in `environment.systemPackages` and `services.flatpak.enable = true;`.

## 1. Install Spotify

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub com.spotify.Client
flatpak run com.spotify.Client
```

Log in, wait a minute, then close it.

## 2. Point Spicetify at it

```sh
set app (flatpak info --user --show-location com.spotify.Client)/files/extra/share/spotify
spicetify config spotify_path $app prefs_path ~/.var/app/com.spotify.Client/config/spotify/prefs
spicetify backup apply
```

## 3. Add Marketplace

```sh
curl -fsSL https://raw.githubusercontent.com/spicetify/marketplace/main/resources/install.sh | sh
```

If it is missing from the sidebar, run `spicetify apply` and restart Spotify.

## Wallpaper colours

Run `./spotify-setup.sh`. A theme installed from Marketplace replaces these colours.
