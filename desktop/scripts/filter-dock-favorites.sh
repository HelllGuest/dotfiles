#!/usr/bin/env bash
# filter-dock-favorites.sh — drop favorite apps whose .desktop file is absent.
set -euo pipefail

command -v gsettings >/dev/null 2>&1 || exit 0
gsettings list-schemas 2>/dev/null | grep -qx org.gnome.shell || exit 0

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
  _fav_new="[$(IFS=,; echo "${_fav_keep[*]}")]"
  _fav_current="$(gsettings get org.gnome.shell favorite-apps)"
  # gsettings prints ', ' between entries; compare ignoring whitespace.
  if [[ "${_fav_current// /}" != "${_fav_new// /}" ]]; then
    gsettings set org.gnome.shell favorite-apps "$_fav_new" || true
  fi
fi

unset _fav_dirs _fav_roots _fav_keep _fav_new _fav_current _app _dir _root
unset -f _fav_add_dir
