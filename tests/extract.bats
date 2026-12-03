#!/usr/bin/env bats
# stage-a/tests/lib/extract.sh: slices end where the block ends, and print
# nothing (status 1) when the end is missing, so callers never run on to EOF.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  SRC="$BATS_TEST_TMPDIR/src.sh"
  cat >"$SRC" <<'EOF'
echo before
# reflector mirrors
{
  printf '%s\n' '--latest 10'
} >/etc/xdg/reflector/reflector.conf
echo AFTER-RANGE
if x; then
  if [ -f "packages/pacman.txt" ]; then
    inner
  fi
  echo AFTER-IF
fi
EOF
}

@test "extract_range stops at its end line" {
  run extract_range "$SRC" '^# reflector mirrors' '^} > ?/etc/xdg/reflector/reflector\.conf$'
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == $'# reflector mirrors\n{\n  printf \'%s\\n\' \'--latest 10\'\n} >/etc/xdg/reflector/reflector.conf' ]]
}

@test "extract_range without its end line prints nothing and fails" {
  run extract_range "$SRC" '^# reflector mirrors' '^} > /etc/xdg/reflector/reflector\.conf$'
  echo "$output"
  [[ $status -eq 1 && -z $output ]]
}

@test "extract_range without its start line prints nothing and fails" {
  run extract_range "$SRC" '^no such start' '^fi$'
  echo "$output"
  [[ $status -eq 1 && -z $output ]]
}

@test "extract_if_block ends at the fi with its own indent" {
  run extract_if_block "$SRC" '^[[:space:]]*if \[ -f "packages/pacman\.txt" \]; then$'
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == $'  if [ -f "packages/pacman.txt" ]; then\n    inner\n  fi' ]]
}

@test "extract_if_block without its fi prints nothing and fails" {
  printf 'if y; then\n  echo RUN-ON\n' >"$BATS_TEST_TMPDIR/open.sh"
  run extract_if_block "$BATS_TEST_TMPDIR/open.sh" '^if y; then$'
  echo "$output"
  [[ $status -eq 1 && -z $output ]]
}
