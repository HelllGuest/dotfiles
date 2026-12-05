#!/usr/bin/env bats
# Terminal configs stay in the shared baseline checked by make terminals-check.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "terminal configs share geometry, scrollback, clipboard and key parity" {
  run bash "$ROOT/scripts/terminals-check.sh"
  echo "$output"
  [ "$status" -eq 0 ]
}
