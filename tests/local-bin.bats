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

@test "leaves a ~/.local/bin link outside the repo unchanged" {
  rm -f "$H/.local/bin"
  mkdir -p "$T/other/bin"
  : >"$T/other/bin/keep-me"
  ln -s "$T/other/bin" "$H/.local/bin"
  run env HOME="$H" bash "$R/scripts/ensure-local-bin.sh"
  [ "$status" -eq 0 ]
  [ -L "$H/.local/bin" ]
  [ "$(readlink "$H/.local/bin")" = "$T/other/bin" ]
  [ -f "$T/other/bin/keep-me" ]
}

@test "migrates when the repo path goes through a symlink" {
  ln -s "$R" "$T/repo-link"
  rm -f "$H/.local/bin"
  ln -s "$T/repo-link/stow/contour/.local/bin" "$H/.local/bin"
  run env HOME="$H" bash "$T/repo-link/scripts/ensure-local-bin.sh"
  [ "$status" -eq 0 ]
  [ -d "$H/.local/bin" ]
  [ ! -L "$H/.local/bin" ]
  [ -f "$H/.local/bin/installed-tool" ]
}

@test "keeps originals when the copy fails partway" {
  [[ $EUID -ne 0 ]] || skip "permission-based failure test does not work as root"
  mkdir -p "$H/.local/bin.dotfiles-migrate"
  chmod 500 "$H/.local/bin.dotfiles-migrate"
  run env HOME="$H" bash "$R/scripts/ensure-local-bin.sh"
  [ "$status" -ne 0 ]
  [ -L "$H/.local/bin" ]
  [ -f "$R/stow/contour/.local/bin/installed-tool" ]
  chmod 700 "$H/.local/bin.dotfiles-migrate"
}

@test "recovers a staged directory left by an interrupted migration" {
  mkdir -p "$H/.local/bin.dotfiles-migrate"
  : >"$H/.local/bin.dotfiles-migrate/staged-tool"
  rm -f "$H/.local/bin"
  run env HOME="$H" bash "$R/scripts/ensure-local-bin.sh"
  [ "$status" -eq 0 ]
  [ -d "$H/.local/bin" ]
  [ -f "$H/.local/bin/staged-tool" ]
}
