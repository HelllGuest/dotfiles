#!/bin/bash

# stow-only.sh
# Applies symlinks for dotfiles that don't require root.

set -e

# Ensure we are in the repo root (e.g. when called via check.sh --fix from elsewhere).
cd "$(dirname "$0")" || exit 1

# Stow targets $HOME. Never sudo ./stow-only.sh.
if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
  echo "error: run as your desktop user, not root (sudo ./stow-only.sh stows into /root)" >&2
  exit 1
fi

echo "Applying dotfiles..."

# Ensure ~/.config and a real ~/.local/bin exist (do not let stow fold it).
bash scripts/ensure-local-bin.sh
mkdir -p "$HOME/.config" "$HOME/.local/bin"

STOW_CMD="stow"
if ! command -v stow >/dev/null 2>&1; then
  echo "GNU Stow not found. Using minimal-stow fallback..."
  STOW_CMD="./scripts/minimal-stow.sh"
  chmod +x scripts/minimal-stow.sh
fi

# shellcheck source=provision/lib/skel.sh
source provision/lib/skel.sh
remove_unmodified_skel "$PWD/stow"
remove_stage_a_seeds "$PWD/stow"
remove_app_templates "$PWD/stow"
# shellcheck source=provision/lib/no-ai.sh
source provision/lib/no-ai.sh
cd stow || exit 1
for dir in */; do
  dir=${dir%/}
  if no_ai_stow_skip "$dir"; then
    echo "○ $dir: AI editor config, left out (--no-ai)"
    continue
  fi
  echo "Processing $dir..."
  if [ "$STOW_CMD" == "stow" ]; then
    stow -R -t "$HOME" "$dir"
  else
    "../$STOW_CMD" "$dir" "$HOME"
  fi
done
cd .. || exit 1

# User units shipped by stow packages are linked, not enabled. daemon-reload
# first: the manager has not seen the freshly linked unit file.
systemctl --user daemon-reload 2>/dev/null || true
systemctl --user enable --now tmp-semgrep-cleanup.timer \
  || echo "○ could not enable tmp-semgrep-cleanup.timer (no user session?)"

echo "Symlinks applied successfully!"
echo ""
echo "GNOME session settings (workspaces, keybindings, etc.) are NOT in stow/."
echo "Mouse/touchpad/keyboard use GNOME defaults (reset by gnome-session-setup.sh)."
