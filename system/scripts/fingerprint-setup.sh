#!/usr/bin/env bash
# fingerprint-setup.sh — fprintd enrollment for GDM
# (P15: Synaptics 06cb:00bd; T14s: Goodix 27c6:6594)
# Run manually after install: ~/dotfiles/system/scripts/fingerprint-setup.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../../provision/lib/pkg-lists.sh
source "$REPO_ROOT/provision/lib/pkg-lists.sh"

echo "→ Installing fprintd..."
install_pkgs fprintd libfprint \
  || {
    echo "✗ fprintd/libfprint not installed" >&2
    exit 1
  }

echo "→ Checking device..."
if ! fprintd-list "$USER" 2>/dev/null | grep -q "finger"; then
  echo "Enroll a finger (follow prompts):"
  fprintd-enroll --finger right-index-finger "$USER"
fi

PAM_GDM="/etc/pam.d/gdm-password"
if ! grep -q "pam_fprintd" "$PAM_GDM" 2>/dev/null; then
  sudo sed -i '1s/^/auth        sufficient  pam_fprintd.so\n/' "$PAM_GDM"
  echo "Added pam_fprintd to $PAM_GDM"
else
  echo "pam_fprintd already in $PAM_GDM"
fi

sudo systemctl enable --now fprintd.service
echo "✓ Fingerprint auth ready for GDM (fingerprint OR password)"
