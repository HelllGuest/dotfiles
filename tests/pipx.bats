#!/usr/bin/env bats
# ai/lib/pipx.sh keeps ~/.local/bin when pipx resolves it through a stow link.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
  mkdir -p "$H/.local" "$T/bin" "$T/repo-bin"
  ln -s "$T/repo-bin" "$H/.local/bin"
  cat >"$T/bin/pipx" <<EOF
#!/bin/sh
printf '%s\n' "$T/repo-bin"
EOF
  chmod +x "$T/bin/pipx"
}

@test "normalizes a pipx dir that resolves to a symlinked ~/.local/bin" {
  run env HOME="$H" PATH="$T/bin:$PATH" \
    bash -c 'source "$1"; pipx_bin_dir' _ "$ROOT/ai/lib/pipx.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "$H/.local/bin" ]
}

@test "keeps a genuinely custom pipx bin dir" {
  mkdir -p "$T/custom-bin"
  cat >"$T/bin/pipx" <<EOF
#!/bin/sh
printf '%s\n' "$T/custom-bin"
EOF
  chmod +x "$T/bin/pipx"
  run env HOME="$H" PATH="$T/bin:$PATH" \
    bash -c 'source "$1"; pipx_bin_dir' _ "$ROOT/ai/lib/pipx.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "$T/custom-bin" ]
}
