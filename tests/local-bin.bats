#!/usr/bin/env bats
# ensure-local-bin.sh: migrate a stow-folded ~/.local/bin to a real directory.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  R="$T/repo"
  H="$T/home"
  mkdir -p "$R/stow/contour/.local/bin" "$R/scripts" "$H/.local"
  cp "$ROOT/scripts/ensure-local-bin.sh" "$R/scripts/"
  : >"$R/stow/contour/.local/bin/contour"
  git -C "$R" init -q
  git -C "$R" add stow/contour/.local/bin/contour
  printf '#!/bin/sh\n' >"$R/stow/contour/.local/bin/installed-tool"
  ln -s "$R/stow/contour/.local/bin" "$H/.local/bin"
}

@test "migrates installed tools out of a stow-folded ~/.local/bin" {
  run env HOME="$H" bash "$R/scripts/ensure-local-bin.sh"
  [ "$status" -eq 0 ]
  [ -d "$H/.local/bin" ]
  [ ! -L "$H/.local/bin" ]
  [ -f "$H/.local/bin/installed-tool" ]
  [ ! -e "$H/.local/bin/contour" ]
  [ ! -e "$R/stow/contour/.local/bin/installed-tool" ]
}

@test "creates a real ~/.local/bin when absent" {
  rm -f "$H/.local/bin"
  run env HOME="$H" bash "$R/scripts/ensure-local-bin.sh"
  [ "$status" -eq 0 ]
  [ -d "$H/.local/bin" ]
  [ ! -L "$H/.local/bin" ]
}
