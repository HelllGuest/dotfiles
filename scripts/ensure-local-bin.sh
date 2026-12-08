#!/usr/bin/env bash
# ensure-local-bin.sh — keep ~/.local/bin real when stow folded it into a package.
set -euo pipefail

# pwd -P: readlink -f below returns the physical path, so the repo path must be
# physical too or a symlinked checkout never matches the case below.
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
BIN="${HOME}/.local/bin"
# Fixed name so a rerun finds files staged by an interrupted run.
TMP="${HOME}/.local/bin.dotfiles-migrate"

# Stow ignores .gitignore and aborts when a package file would land on an
# existing target. A crash between the swap and the delete leaves the copied
# tool in the package, so drop untracked package files whose name is already
# present in the real ~/.local/bin. Never follow a migrated tool's own link:
# comparing final targets would keep the leftover when both point at /usr/bin.
prune_stow_leftovers() {
  local pkg rel entry base t one_hop entry_path
  for pkg in "$REPO_ROOT"/stow/*/.local/bin; do
    [[ -d $pkg ]] || continue
    rel="${pkg#"$REPO_ROOT"/}"
    for entry in "$pkg"/*; do
      [[ -e $entry || -L $entry ]] || continue
      # Directories are linked file-by-file by stow; leave them alone.
      if [[ -d $entry && ! -L $entry ]]; then
        continue
      fi
      base="${entry##*/}"
      if git -C "$REPO_ROOT" ls-files --error-unmatch "$rel/$base" >/dev/null 2>&1; then
        continue
      fi
      if [[ -e $BIN/$base || -L $BIN/$base ]]; then
        # Stow may have linked an uncommitted package file into ~/.local/bin.
        # Same one-hop target means the package file is the only copy: keep it.
        if [[ -L $BIN/$base ]]; then
          t="$(readlink -- "$BIN/$base")"
          [[ $t == /* ]] || t="$BIN/$t"
          one_hop="$(readlink -f -- "$(dirname -- "$t")" 2>/dev/null || true)/$(basename -- "$t")"
          entry_path="$(readlink -f -- "$pkg" 2>/dev/null || true)/$base"
          [[ $one_hop == "$entry_path" ]] && continue
        fi
        rm -rf -- "${pkg:?}/$base"
      fi
    done
  done
}

# Recover an interrupted run before anything touches the link.
if [[ -d $TMP ]]; then
  if [[ ! -e $BIN && ! -L $BIN ]]; then
    # Crash after the link was removed, before the staged dir was moved in.
    mv "$TMP" "$BIN"
    echo "→ recovered ~/.local/bin from an interrupted migration"
  elif [[ -d $BIN && ! -L $BIN ]]; then
    # Migration already finished; keep anything the staged copy has extra.
    cp -a -n "$TMP"/. "$BIN"/ 2>/dev/null || true
    rm -rf "$TMP"
  fi
fi

if [[ ! -L $BIN ]]; then
  mkdir -p "$BIN"
  prune_stow_leftovers
  exit 0
fi

TARGET="$(readlink -f "$BIN" 2>/dev/null || true)"
case "$TARGET" in
  "$REPO_ROOT"/stow/*/.local/bin) ;;
  *)
    mkdir -p "$BIN"
    exit 0
    ;;
esac

# Stage non-stow-managed tools first and keep every original. The link is only
# replaced after all copies succeed, so a failure cannot strand a tool in a
# temp dir that no longer has a matching original.
mkdir -p "$TMP"
shopt -s nullglob dotglob
REL="${TARGET#"$REPO_ROOT"/}"
for f in "$TARGET"/*; do
  base="${f##*/}"
  if git -C "$REPO_ROOT" ls-files --error-unmatch "$REL/$base" >/dev/null 2>&1; then
    continue
  fi
  cp -a -- "$f" "$TMP/"
done
shopt -u nullglob dotglob

rm -f "$BIN"
mv "$TMP" "$BIN"
prune_stow_leftovers
echo "→ migrated ~/.local/bin out of the stow package (real directory)"
