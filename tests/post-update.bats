#!/usr/bin/env bats
# post-update.sh --full: system upgrade picks paru, else yay, else pacman, so
# AUR packages are updated on hosts that only have yay.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  mkdir -p "$T/bin" "$T/core"
  local c
  for c in bash sh cat dirname; do ln -s "$(command -v "$c")" "$T/core/$c"; done
}

# stub NAME…: commands that log "NAME ARGS" to $T/calls.log.
stub() {
  local n
  for n; do
    printf '#!/bin/sh\necho "%s $*" >>"%s/calls.log"\n' "$n" "$T" >"$T/bin/$n"
    chmod +x "$T/bin/$n"
  done
}
# The --full upgrade block, run under a PATH of stubs only (fail-closed slice).
upgrade() {
  local blk
  blk="$(extract_if_block "$ROOT/provision/scripts/post-update.sh" '^if \[\[ \$FULL -eq 1 \]\]; then$')"
  PATH="$T/bin:$T/core" bash -c 'FULL=1; FAILED=0; fail() { echo "warning: $*"; FAILED=1; }
'"$blk"'
echo "FAILED=$FAILED"' 2>&1
}

@test "paru is preferred when present" {
  stub paru yay pacman sudo
  run upgrade
  echo "$output"
  [[ $(cat "$T/calls.log") == 'paru -Syu' && ${lines[-1]} == FAILED=0 ]]
}

@test "yay updates system and AUR when paru is missing" {
  stub yay pacman sudo
  run upgrade
  echo "$output"
  [[ $(cat "$T/calls.log") == 'yay -Syu' && ${lines[-1]} == FAILED=0 ]]
}

@test "plain pacman is the fallback and says AUR is not updated" {
  stub pacman sudo
  run upgrade
  echo "$output"
  [[ $(cat "$T/calls.log") == 'sudo pacman -Syu' && $output == *'AUR packages not updated'* ]]
}

@test "no paru, yay or pacman is a recorded failure, not a silent no-op" {
  stub sudo
  run upgrade
  echo "$output"
  [[ ! -e $T/calls.log && $output == *'warning: no paru, yay or pacman'* && ${lines[-1]} == FAILED=1 ]]
}

@test "a missing repo script is a recorded failure, not a skip" {
  local pu="$T/pu"
  mkdir -p "$pu/provision/scripts"
  cp "$ROOT/provision/scripts/post-update.sh" "$pu/provision/scripts/"
  # No flatpak/nvim/tldr on PATH; fc-cache stubbed; ops hygiene opted out.
  stub fc-cache
  run env PATH="$T/bin:$T/core" SKIP_OPS_HYGIENE=1 bash "$pu/provision/scripts/post-update.sh"
  echo "$output"
  [[ $status -eq 1 && $output == *'warning: install-flatpaks.sh failed'* ]]
}

@test "a failing upgrade is recorded" {
  printf '#!/bin/sh\nexit 1\n' >"$T/bin/yay"
  chmod +x "$T/bin/yay"
  run upgrade
  echo "$output"
  [[ $output == *'warning: yay -Syu failed'* && ${lines[-1]} == FAILED=1 ]]
}
