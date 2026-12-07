#!/usr/bin/env bash
# gnome-session-setup.sh — GNOME session dconf, extensions, cleanup

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STOW_DIR="$REPO_ROOT/stow"

echo "→ GNOME session setup..."

# shellcheck source=../../provision/lib/pkg-lists.sh
source "$REPO_ROOT/provision/lib/pkg-lists.sh"
SESSION_FAILED=0
PAC_PKGS=(gnome-shell-extensions gnome-tweaks inter-font)
if ! install_pkgs "${PAC_PKGS[@]}"; then
  echo "✗ GNOME packages not installed: ${PAC_PKGS[*]}" >&2
  SESSION_FAILED=1
fi

mkdir -p "$HOME/.config"
cd "$STOW_DIR" || exit 1
# install.sh already stows proton-vpn without --adopt; never --adopt (would
# overwrite tracked repo files with modified live copies).
if ! stow -R -t "$HOME" proton-vpn 2>/dev/null; then
  echo "⚠ stow proton-vpn skipped (already present or conflict)" >&2
fi

if [[ -f "$REPO_ROOT/desktop/gnome/dconf/user.conf" ]]; then
  echo "→ Applying session dconf..."
  dconf load / <"$REPO_ROOT/desktop/gnome/dconf/user.conf"
fi

# Drop dock favorites whose desktop file is not installed (e.g. --minimal
# skips the AI IDEs but the baseline dconf list still names codium.desktop).
if command -v gsettings >/dev/null 2>&1 \
  && gsettings list-schemas 2>/dev/null | grep -qx org.gnome.shell; then
  _fav_dirs=()
  _fav_add_dir() {
    local _d
    for _d in "${_fav_dirs[@]}"; do [[ $_d == "$1" ]] && return 0; done
    _fav_dirs+=("$1")
  }
  IFS=: read -r -a _fav_roots <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for _root in "${_fav_roots[@]}"; do
    [[ -n $_root ]] || continue
    _fav_add_dir "$_root/applications"
    _fav_add_dir "$_root/flatpak/exports/share/applications"
  done
  _fav_add_dir /var/lib/flatpak/exports/share/applications
  _fav_keep=()
  for _app in $(gsettings get org.gnome.shell favorite-apps | tr -d "[],'"); do
    for _dir in "${_fav_dirs[@]}"; do
      if [[ -f "$_dir/$_app" ]]; then
        _fav_keep+=("'$_app'")
        break
      fi
    done
  done
  if ((${#_fav_keep[@]} > 0)); then
    _fav_new="[$(
      IFS=,
      echo "${_fav_keep[*]}"
    )]"
    _fav_current="$(gsettings get org.gnome.shell favorite-apps)"
    # gsettings prints ', ' between entries; compare without whitespace.
    if [[ "${_fav_current// /}" != "${_fav_new// /}" ]]; then
      gsettings set org.gnome.shell favorite-apps "$_fav_new" || true
    fi
  fi
  unset _fav_dirs _fav_roots _fav_keep _fav_new _fav_current _app _dir _root
  unset -f _fav_add_dir
fi

if [[ -f "$REPO_ROOT/desktop/scripts/reset-input-defaults.sh" ]]; then
  bash "$REPO_ROOT/desktop/scripts/reset-input-defaults.sh" || true
fi

if [[ -f "$REPO_ROOT/desktop/scripts/cleanup-input-overrides.sh" ]]; then
  bash "$REPO_ROOT/desktop/scripts/cleanup-input-overrides.sh" || true
fi

# Fetch EGO zips (BMS, Full pack, Caffeine, Dash2Dock), then enable extensions.txt.
# SKIP_GNOME_EXTENSIONS=1: ./install.sh does this itself later, as recorded steps.
if [[ ${SKIP_GNOME_EXTENSIONS:-0} != 1 && -f "$REPO_ROOT/desktop/scripts/install-extensions.sh" ]]; then
  echo "→ Fetching/enabling GNOME extensions..."
  if ! GNOME_EXT_FETCH=1 bash "$REPO_ROOT/desktop/scripts/install-extensions.sh"; then
    echo "✗ GNOME extension enable failed" >&2
    SESSION_FAILED=1
  fi
fi

if [[ -f "$REPO_ROOT/desktop/gnome/dconf/extensions.conf" ]]; then
  echo "→ Applying extension dconf..."
  dconf load / <"$REPO_ROOT/desktop/gnome/dconf/extensions.conf" || true
fi

systemctl --user daemon-reload 2>/dev/null || true
# Drop leftover tablet watcher from older installs.
systemctl --user disable --now yoga-tablet-mode.service 2>/dev/null || true

fc-cache -fv &>/dev/null || true

if ((SESSION_FAILED)); then
  echo "✗ GNOME session setup finished with failures (see above)" >&2
  exit 1
fi
echo ""
echo "✓ GNOME session configured."
echo "  Log out/in (or restart GNOME Shell) to reload extensions."
echo "  Super+1-4 workspaces | Super+Return kitty | Shell 51"
