#!/usr/bin/env bash
# privacy-guard.sh — remove local activity traces left by normal desktop use.
#
# User scope (default clean):
#   shell history (zsh/bash/fish), recent-files list, thumbnails, Trash,
#   tracker search cache, and the user journal.
# Opt-in:
#   --atuin    Atuin history database (opt-in; destroys synced history)
#   --system   system journal, wtmp/btmp/lastlog, root shell history (root/sudo)
#
# Usage:
#   bash security/scripts/privacy-guard.sh [status|clean] [--dry-run] [--yes] [--atuin] [--system] [--all]
#
# clean asks for confirmation unless --yes. Non-interactive runs need --yes.
# Never touches browser profiles, secrets, packages, or this repository.
set -euo pipefail
umask 077

MODE=status
DRY=0
ASSUME_YES=0
WITH_ATUIN=0
WITH_SYSTEM=0

say() { printf '→ %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

usage() { sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d'; }

while (($#)); do
  case $1 in
    status | clean) MODE=$1 ;;
    --dry-run) DRY=1 ;;
    --yes | -y) ASSUME_YES=1 ;;
    --atuin) WITH_ATUIN=1 ;;
    --system) WITH_SYSTEM=1 ;;
    --all)
      WITH_ATUIN=1
      WITH_SYSTEM=1
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "unknown option: $1 (try --help)" ;;
  esac
  shift
done

[[ -n ${HOME:-} && $HOME == /* ]] \
  || die "refusing: HOME must be an absolute path (got: ${HOME:-<unset>})"
[[ -d $HOME ]] || die "refusing: HOME does not exist: $HOME"
H=$(readlink -f -- "$HOME")
[[ $H != / ]] || die "refusing: HOME resolves to /"

# Honor XDG dirs only when they stay inside HOME (never clean another tree
# because the caller exported XDG_* or ran with a different HOME). Resolve
# first: "$HOME/../elsewhere" passes a plain string prefix check.
canon_dir() { readlink -f -- "$1" 2>/dev/null || printf '%s' "$1"; }
state_home=$(canon_dir "${XDG_STATE_HOME:-$H/.local/state}")
[[ $state_home == "$H"/* ]] || state_home="$H/.local/state"
data_home=$(canon_dir "${XDG_DATA_HOME:-$H/.local/share}")
[[ $data_home == "$H"/* ]] || data_home="$H/.local/share"
cache_home=$(canon_dir "${XDG_CACHE_HOME:-$H/.cache}")
[[ $cache_home == "$H"/* ]] || cache_home="$H/.cache"

# This tree moves zsh/bash history to XDG state; keep the legacy names too.
history_files=(
  "$state_home/zsh/history"
  "$state_home/bash/history"
  "$H/.zsh_history"
  "$H/.bash_history"
  "$data_home/fish/fish_history"
)
recent_files=("$data_home/recently-used.xbel")
thumb_dir="$cache_home/thumbnails"
trash_dirs=("$data_home/Trash/files" "$data_home/Trash/info")
tracker_dirs=("$cache_home/tracker3" "$cache_home/tracker")
atuin_files=(
  "$data_home/atuin/history.db"
  "$data_home/atuin/history.db-wal"
  "$data_home/atuin/history.db-shm"
)

size_of() { du -sh -- "$1" 2>/dev/null | cut -f1; }

remove_file() {
  local label=$1 path=$2
  [[ -e $path || -L $path ]] || return 0
  if ((DRY)); then
    say "would remove $label: $path ($(size_of "$path"))"
    return 0
  fi
  if rm -f -- "$path"; then
    say "removed $label: $path"
  else
    warn "could not remove $label: $path"
  fi
}

clear_dir() {
  local label=$1 dir=$2 count
  [[ -d $dir ]] || return 0
  if [[ -L $dir ]]; then
    warn "skipping symlinked $label: $dir"
    return 0
  fi
  count=$(find "$dir" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)
  ((count)) || return 0
  if ((DRY)); then
    say "would clear $label ($count entries, $(size_of "$dir")): $dir"
    return 0
  fi
  if find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +; then
    say "cleared $label ($count entries): $dir"
  else
    warn "could not clear $label: $dir"
  fi
}

as_root() {
  if ((EUID == 0)); then
    "$@"
  else
    sudo "$@"
  fi
}

status_report() {
  local f found=0
  for f in "${history_files[@]}"; do
    [[ -e $f ]] || continue
    printf '  %-12s %s (%s)\n' "history" "$f" "$(size_of "$f")"
    found=1
  done
  for f in "${recent_files[@]}"; do
    [[ -e $f ]] || continue
    printf '  %-12s %s (%s)\n' "recent" "$f" "$(size_of "$f")"
    found=1
  done
  if ((WITH_ATUIN)); then
    for f in "${atuin_files[@]}"; do
      [[ -e $f ]] || continue
      printf '  %-12s %s (%s)\n' "atuin" "$f" "$(size_of "$f")"
      found=1
    done
  fi
  for f in "$thumb_dir" "${trash_dirs[@]}" "${tracker_dirs[@]}"; do
    [[ -d $f ]] || continue
    printf '  %-12s %s (%s)\n' "cache" "$f" "$(size_of "$f")"
    found=1
  done
  if [[ ${PRIVACY_GUARD_SKIP_JOURNAL:-0} != 1 ]] && command -v journalctl >/dev/null 2>&1; then
    printf '  %-12s user journal (journalctl --user)\n' "journal"
    found=1
  fi
  if ((WITH_SYSTEM)); then
    printf '  %-12s system journal, wtmp/btmp/lastlog, root history (--system)\n' "system"
    found=1
  fi
  ((found)) || say "nothing to remove"
}

if [[ $MODE == status ]]; then
  say "privacy traces under $H"
  status_report
  exit 0
fi

if ((! ASSUME_YES && ! DRY)); then
  prompt='Remove local history, recents, thumbnails, Trash, search cache, and user journal'
  ((WITH_ATUIN)) && prompt+=', and the Atuin history database'
  ((WITH_SYSTEM)) && prompt+=', plus system logs and root history (root/sudo)'
  prompt+='? [y/N] '
  printf '%s' "$prompt" >&2
  answer=''
  if [[ -t 0 ]]; then
    read -r answer || true
  elif { : </dev/tty; } 2>/dev/null; then
    read -r answer </dev/tty || true
  else
    die "refusing to clean without --yes when no terminal is available"
  fi
  case ${answer,,} in
    y | yes) ;;
    *)
      say "aborted"
      exit 0
      ;;
  esac
fi

warn "close other shells first: a running shell can rewrite its history on exit"

for f in "${history_files[@]}"; do
  remove_file "history" "$f"
done
for f in "${recent_files[@]}"; do
  remove_file "recent files" "$f"
done
clear_dir "thumbnails" "$thumb_dir"
for d in "${trash_dirs[@]}"; do
  clear_dir "Trash" "$d"
done
for d in "${tracker_dirs[@]}"; do
  clear_dir "search cache" "$d"
done
if ((WITH_ATUIN)); then
  for f in "${atuin_files[@]}"; do
    remove_file "Atuin history" "$f"
  done
fi

if [[ ${PRIVACY_GUARD_SKIP_JOURNAL:-0} != 1 ]] && command -v journalctl >/dev/null 2>&1; then
  if ((DRY)); then
    say "would rotate and vacuum the user journal"
  else
    journalctl --user --rotate --vacuum-time=1s >/dev/null 2>&1 \
      || journalctl --user --vacuum-time=1s >/dev/null 2>&1 \
      || warn "could not vacuum the user journal"
  fi
fi

if ((WITH_SYSTEM)); then
  if ((DRY)); then
    say "would rotate and vacuum the system journal"
    say "would truncate /var/log/wtmp, /var/log/btmp, and /var/log/lastlog"
    say "would remove root shell history"
  else
    as_root journalctl --rotate >/dev/null 2>&1 || warn "could not rotate the system journal"
    as_root journalctl --vacuum-time=1s >/dev/null 2>&1 || warn "could not vacuum the system journal"
    # -c: never create a missing accounting file with the script's umask.
    as_root truncate -c -s 0 /var/log/wtmp /var/log/btmp /var/log/lastlog 2>/dev/null \
      || warn "could not truncate wtmp/btmp/lastlog"
    for f in /root/.bash_history /root/.zsh_history \
      /root/.local/state/zsh/history /root/.local/state/bash/history; do
      as_root rm -f -- "$f" 2>/dev/null || warn "could not remove $f"
    done
  fi
fi

say "done"
