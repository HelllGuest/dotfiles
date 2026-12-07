#!/usr/bin/env bash
# filter-dock-favorites.sh — drop favorite apps whose .desktop file is absent.
set -euo pipefail

# shellcheck source=../lib/app-dirs.sh
source "$(dirname "$0")/../lib/app-dirs.sh"

command -v gsettings >/dev/null 2>&1 || exit 0
gsettings list-schemas 2>/dev/null | grep -qx org.gnome.shell || exit 0

mapfile -t _fav_dirs < <(app_dirs)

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
  # gsettings prints ', ' between entries; compare ignoring whitespace.
  if [[ "${_fav_current// /}" != "${_fav_new// /}" ]]; then
    gsettings set org.gnome.shell favorite-apps "$_fav_new" || true
  fi
fi
