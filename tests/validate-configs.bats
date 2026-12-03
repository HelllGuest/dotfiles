#!/usr/bin/env bats
# validate-configs.sh: each Ghostty config problem gets its own message.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  mkdir -p "$T/bin"
}

# ghostty_check OUTPUT: the Ghostty block, with a ghostty that prints OUTPUT
# (rg stands in as grep -E: CI images may lack ripgrep).
ghostty_check() {
  local blk
  blk="$(extract_if_block "$ROOT/scripts/validate-configs.sh" '^if command -v ghostty ')"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$1" >"$T/bin/ghostty"
  chmod +x "$T/bin/ghostty"
  PATH="$T/bin:$PATH" bash -c 'FAIL=0
warn() { echo "⚠ $*"; }; ok() { echo "✓ $*"; }; fail() { echo "✗ $*"; FAIL=1; }
rg() { grep -E "$@"; }
'"$blk"'
echo "FAIL=$FAIL"'
}

@test "two config files are reported as such, not as an empty file" {
  run ghostty_check 'warning(config): both config files `a/config` and `a/config.ghostty` exist.'
  echo "$output"
  [[ $output == *'both config and config.ghostty exist'* && $output != *'is empty'* && ${lines[-1]} == FAIL=1 ]]
}

@test "an empty config file is reported as empty" {
  run ghostty_check 'error: FileIsEmpty'
  echo "$output"
  [[ $output == *'a config file is empty'* && $output != *'both config'* && ${lines[-1]} == FAIL=1 ]]
}

@test "a clean Ghostty config passes" {
  run ghostty_check ''
  echo "$output"
  [[ $output == *'ghostty config loads'* && ${lines[-1]} == FAIL=0 ]]
}
