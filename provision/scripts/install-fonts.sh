#!/bin/bash

# install-fonts.sh
# Top Nerd Fonts for terminals, Starship, and editors. Fails (nonzero) when the
# package batch or the Nerd Font verification fails; no "installed" success on
# a swallowed pacman error.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/pkg-lists.sh
source "$REPO_ROOT/provision/lib/pkg-lists.sh"

echo "Installing fonts..."

NERD_FONTS=(
  # Terminal / prompt staples
  ttf-jetbrains-mono-nerd
  ttf-meslo-nerd
  ttf-firacode-nerd
  ttf-cascadia-mono-nerd
  ttf-cascadia-code-nerd
  ttf-hack-nerd
  # Popular coding fonts
  ttf-iosevka-nerd
  ttf-iosevkaterm-nerd
  ttf-victor-mono-nerd
  ttf-ibmplex-mono-nerd
  ttf-sourcecodepro-nerd
  ttf-dejavu-nerd
  otf-geist-mono-nerd
  otf-commit-mono-nerd
  # Symbol fallback for mixed font configs
  ttf-nerd-fonts-symbols-common
)

UI_FONTS=(
  inter-font
  noto-fonts
  noto-fonts-emoji
)

if ! install_pkgs "${NERD_FONTS[@]}" "${UI_FONTS[@]}"; then
  echo "✗ fonts not installed (see pacman above)" >&2
  exit 1
fi

fc-cache -fv
# grep -c (not -q): -q closes the pipe early and pipefail would read that as a
# failed pipeline even when fonts exist.
_nerd_count="$(fc-list : family 2>/dev/null | grep -ci 'Nerd Font' || true)"
if [ "${_nerd_count:-0}" -eq 0 ]; then
  echo "✗ no Nerd Fonts found after install" >&2
  exit 1
fi
unset _nerd_count
echo "✓ fonts installed and cache updated"

echo ""
echo "Installed Nerd Fonts:"
fc-list : family | grep -i 'Nerd Font' | sort -u
