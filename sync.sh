#!/usr/bin/env bash
# Copy your live dotfiles into this repo, commit, and push to GitHub.
#   ./sync.sh "what changed"
set -euo pipefail
repo="$(cd "$(dirname "$0")" && pwd)"
etc="${NIXOS_DIR:-/etc/nixos}"
conf="$HOME/.config"
cd "$repo"
command -v gh >/dev/null || { echo "Add gh to environment.systemPackages and rebuild first." >&2; exit 1; }

# First run only: bring in the system config. After that, edit it HERE.
if [[ ! -f nixos/configuration.nix ]]; then
  mkdir -p nixos
  cp -r "$etc"/{configuration.nix,hardware-configuration.nix,gtk-live-css} nixos/
  cp "$etc/flake.lock" . 2>/dev/null || true
fi

for d in fastfetch kitty Kvantum hypr fish cava quickshell rofi qt5ct qt6ct swayosd gtk-3.0 gtk-4.0 matugen; do
  [[ -d "$conf/$d" ]] || continue
  rm -rf "config/$d"; mkdir -p config
  cp -rL "$conf/$d" "config/$d" || echo "warning: some files in $d were not copied"
done
find config \( -name secrets.json -o -name fish_variables -o -name '*.bak' -o -name '*.bak.*' \) -delete
find config -depth \( -name .git -o -name __pycache__ \) -exec rm -rf {} +
# personal files stay off the public repo
rm -rf config/quickshell/pictures config/quickshell/preferences.json \
  config/quickshell/desktop-widgets.json config/gtk-3.0/bookmarks
# replace your home path so the repo works for any username
{ grep -rlIF "$HOME" config || true; } | while IFS= read -r f; do sed -i "s|$HOME|__HOME__|g" "$f"; done

[[ -d .git ]] || git init -b main
gh auth status >/dev/null 2>&1 || gh auth login
if ! git config user.name >/dev/null; then
  read -rp "Your name for git: " n; git config user.name "$n"
  read -rp "Your email for git: " e; git config user.email "$e"
fi
git add -A
if git grep --cached -nIiE '(token|api_?key|password)[[:space:]]*[=:][[:space:]]*["'\'']?[A-Za-z0-9_-]{12,}' -- . ':!sync.sh'; then
  read -rp "These lines may be secrets. Publish anyway? [y/N] " a; [[ $a == y ]] || exit 1
fi
git diff --cached --quiet || git commit -m "${1:-Update Tinted}"
if git remote get-url origin >/dev/null 2>&1; then
  git push -u origin main
else
  gh repo create tinted --public --source=. --push \
    --description "Tinted: my NixOS + Hyprland + Quickshell desktop"
fi
