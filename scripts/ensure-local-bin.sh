#!/usr/bin/env bash
# ensure-local-bin.sh — keep ~/.local/bin real when stow folded it into a package.
set -euo pipefail

# pwd -P: readlink -f below returns the physical path, so the repo path must be
# physical too or a symlinked checkout never matches the case below.
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
BIN="${HOME}/.local/bin"
# Fixed name so a rerun finds files staged by an interrupted run.
TMP="${HOME}/.local/bin.dotfiles-migrate"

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
moved=()
for f in "$TARGET"/*; do
  base="${f##*/}"
  if git -C "$REPO_ROOT" ls-files --error-unmatch "$REL/$base" >/dev/null 2>&1; then
    continue
  fi
  cp -a -- "$f" "$TMP/"
  moved+=("$base")
done
shopt -u nullglob dotglob

rm -f "$BIN"
mv "$TMP" "$BIN"

# Originals are safe in the real directory now; remove them from the package.
for base in ${moved[@]+"${moved[@]}"}; do
  rm -rf -- "${TARGET:?}/$base"
done
echo "→ migrated ~/.local/bin out of the stow package (real directory)"
