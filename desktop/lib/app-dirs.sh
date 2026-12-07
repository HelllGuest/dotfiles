# shellcheck shell=bash
# app-dirs.sh — XDG application directories, one per line.

app_dirs() {
  local root
  local -a roots=() dirs=() dirs_out=()
  IFS=: read -r -a roots <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for root in "${roots[@]}"; do
    [[ -n $root ]] || continue
    dirs+=("$root/applications" "$root/flatpak/exports/share/applications")
  done
  dirs+=(/var/lib/flatpak/exports/share/applications)
  local d seen
  dirs_out=()
  for d in "${dirs[@]}"; do
    seen=0
    for root in "${dirs_out[@]}"; do [[ $root == "$d" ]] && {
      seen=1
      break
    }; done
    ((seen)) || dirs_out+=("$d")
  done
  printf '%s\n' "${dirs_out[@]}"
}
