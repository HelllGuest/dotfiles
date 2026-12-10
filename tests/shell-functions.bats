#!/usr/bin/env bats
# .shell-functions: palette fallback works in zsh and through the stow symlink.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  cp "$ROOT/stow/zsh/.shell-functions" "$T/.shell-functions"
  mkdir -p "$T/home"
}

@test "zsh defines the rice palette with no sibling .rice-colors" {
  command -v zsh >/dev/null || skip "zsh not installed"
  run env HOME="$T/home" XDG_STATE_HOME="$T/state" XDG_CONFIG_HOME="$T/cfg" \
    zsh -f -c 'source "$1" >/dev/null 2>&1; whence -w _rice_apply_palette; _rice_apply_cli; print -r -- "rc=$?"' \
    _ "$T/.shell-functions"
  [ "$status" -eq 0 ]
  [[ $output == *"_rice_apply_palette: function"* ]]
  [[ $output == *"rc=0"* ]]
}

@test "zsh finds .rice-colors through a stowed symlink" {
  command -v zsh >/dev/null || skip "zsh not installed"
  ln -s "$ROOT/stow/zsh/.shell-functions" "$T/linked-functions"
  run env HOME="$T/home" XDG_STATE_HOME="$T/state" XDG_CONFIG_HOME="$T/cfg" \
    zsh -f -c 'source "$1" >/dev/null 2>&1; whence -w _rice_apply_palette; print -r -- "applied=${_RICE_APPLIED_PALETTE:-}"' \
    _ "$T/linked-functions"
  [ "$status" -eq 0 ]
  [[ $output == *"_rice_apply_palette: function"* ]]
  [[ $output == *"applied=gruvbox_dark"* ]]
}
