#!/usr/bin/env bash
# ensure-local-bin.sh — keep ~/.local/bin real when stow folded it into a package.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${HOME}/.local/bin"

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

# Copy non-stow-managed tools out before replacing the folded directory link.
TMP="${HOME}/.local/bin.dotfiles-migrate.$$"
rm -rf "$TMP"
mkdir -p "$TMP"
shopt -s nullglob dotglob
REL="${TARGET#"$REPO_ROOT"/}"
for f in "$TARGET"/*; do
  base="${f##*/}"
  if git -C "$REPO_ROOT" ls-files --error-unmatch "$REL/$base" >/dev/null 2>&1; then
    continue
  fi
  cp -a "$f" "$TMP/"
  rm -rf "$f"
done
shopt -u nullglob dotglob

rm -f "$BIN"
mv "$TMP" "$BIN"
echo "→ migrated ~/.local/bin out of the stow package (real directory)"
