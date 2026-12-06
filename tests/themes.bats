#!/usr/bin/env bats
# Rice palettes: generated files match themes/*.toml and the public modes list.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  H="$BATS_TEST_TMPDIR/home"
  mkdir -p "$H"
  for pkg in kitty ghostty alacritty starship btop fastfetch nvim contour; do
    cp -a "$ROOT/stow/$pkg/." "$H/"
  done
}

rice() {
  env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" \
    XDG_STATE_HOME="$H/.local/state" \
    bash -c "source '$ROOT/stow/zsh/.shell-functions' >/dev/null 2>&1; rice-theme $*"
}

@test "generated rice files match canonical palettes" {
  run python3 "$ROOT/scripts/gen-themes.py" --check
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "rice-theme lists every mode" {
  run rice --list
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *gruvbox-light* ]]
  [[ $output == *secops-light* ]]
  [[ $output == *auto* ]]
}

@test "rice-theme dry-run resolves all four palettes" {
  for theme in gruvbox gruvbox-light secops secops-light; do
    run rice --dry "$theme"
    [ "$status" -eq 0 ]
    [[ $output == *"theme → $theme"* ]]
  done
}

@test "open shells refresh CLI colors and read btm from the saved palette" {
  mkdir -p "$H/.local/state/dotfiles/theme"
  printf 'gruvbox_dark\n' >"$H/.local/state/dotfiles/theme/starship"
  run env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" \
    XDG_STATE_HOME="$H/.local/state" bash -c "
      source '$ROOT/stow/zsh/.shell-functions' >/dev/null 2>&1
      echo \"before=\${BAT_THEME:-unset}\"
      printf 'secops\n' >\"\$XDG_STATE_HOME/dotfiles/theme/starship\"
      _rice_palette_refresh
      echo \"after=\${BAT_THEME:-unset} btm=\$(_rice_palette_btm secops_light)\"
    "
  [ "$status" -eq 0 ]
  [[ $output == *before=gruvbox-dark* ]]
  [[ $output == *after=Nord* ]]
  [[ $output == *btm=nord-light* ]]
}
