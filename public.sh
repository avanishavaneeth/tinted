#!/usr/bin/env bash
# First public upload: fresh history, hidden email, then sync.sh creates the repo.
set -euo pipefail
cd "$(dirname "$0")"
gh auth status >/dev/null 2>&1 || gh auth login
if gh repo view tinted >/dev/null 2>&1; then
  echo "A repo called tinted already exists. Delete it on github.com (Settings, bottom of the page), then run this again."
  exit 1
fi
rm -rf .git config
git init -b main
login=$(gh api user -q .login)
git config user.name "$login"
git config user.email "$(gh api user -q .id)+$login@users.noreply.github.com"
./sync.sh "Tinted: first version"
