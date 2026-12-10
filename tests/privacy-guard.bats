#!/usr/bin/env bats
# privacy-guard.sh: local trace removal stays inside HOME and is opt-in for extras.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
  mkdir -p "$H/.local/share/fish" "$H/.local/share/atuin" "$H/.local/share/Trash/files" \
    "$H/.local/share/Trash/info" "$H/.cache/thumbnails/normal" \
    "$H/.local/state/zsh" "$H/.local/state/bash"
  printf 'zsh\n' >"$H/.local/state/zsh/history"
  printf 'bash\n' >"$H/.local/state/bash/history"
  printf 'old zsh\n' >"$H/.zsh_history"
  printf 'old bash\n' >"$H/.bash_history"
  printf 'fish\n' >"$H/.local/share/fish/fish_history"
  printf 'recent\n' >"$H/.local/share/recently-used.xbel"
  printf 'png\n' >"$H/.cache/thumbnails/normal/thumb.png"
  printf 'junk\n' >"$H/.local/share/Trash/files/junk"
  printf 'junkinfo\n' >"$H/.local/share/Trash/info/junk.trashinfo"
  printf 'atuin\n' >"$H/.local/share/atuin/history.db"
  printf 'keep\n' >"$H/keep.txt"
  run_guard() {
    env HOME="$H" PRIVACY_GUARD_SKIP_JOURNAL=1 bash "$ROOT/security/scripts/privacy-guard.sh" "$@"
  }
}

@test "status lists traces and changes nothing" {
  run run_guard status
  [ "$status" -eq 0 ]
  [[ $output == *".zsh_history"* ]]
  [[ $output == *"recently-used.xbel"* ]]
  [[ $output == *"thumbnails"* ]]
  [[ $output == *"Trash"* ]]
  [ -f "$H/.zsh_history" ]
  [ -f "$H/.local/share/atuin/history.db" ]
}

@test "clean --dry-run reports and removes nothing" {
  run run_guard clean --dry-run --yes
  [ "$status" -eq 0 ]
  [[ $output == *"would remove"* ]]
  [[ $output == *"would clear"* ]]
  [ -f "$H/.zsh_history" ]
  [ -f "$H/.cache/thumbnails/normal/thumb.png" ]
  [ -f "$H/keep.txt" ]
}

@test "clean removes user traces and keeps unrelated files" {
  run run_guard clean --yes
  [ "$status" -eq 0 ]
  [ ! -e "$H/.local/state/zsh/history" ]
  [ ! -e "$H/.local/state/bash/history" ]
  [ ! -e "$H/.zsh_history" ]
  [ ! -e "$H/.bash_history" ]
  [ ! -e "$H/.local/share/fish/fish_history" ]
  [ ! -e "$H/.local/share/recently-used.xbel" ]
  [ -z "$(find "$H/.cache/thumbnails" -mindepth 1 -print -quit)" ]
  [ -z "$(find "$H/.local/share/Trash/files" -mindepth 1 -print -quit)" ]
  [ -z "$(find "$H/.local/share/Trash/info" -mindepth 1 -print -quit)" ]
  [ -f "$H/keep.txt" ]
  [ -f "$H/.local/share/atuin/history.db" ]
}

@test "clean --atuin also removes the Atuin database" {
  run run_guard clean --yes --atuin
  [ "$status" -eq 0 ]
  [ ! -e "$H/.local/share/atuin/history.db" ]
  [ -f "$H/keep.txt" ]
}

@test "clean --system --dry-run prints the root plan without running it" {
  run run_guard clean --dry-run --system --yes
  [ "$status" -eq 0 ]
  [[ $output == *"system journal"* ]]
  [[ $output == *"wtmp"* ]]
  [[ $output == *"root shell history"* ]]
}

@test "refuses HOME=/" {
  run env HOME=/ PRIVACY_GUARD_SKIP_JOURNAL=1 bash "$ROOT/security/scripts/privacy-guard.sh" clean --yes
  [ "$status" -ne 0 ]
  [[ $output == *"refusing"* ]]
}

@test "refuses clean without --yes when no terminal is available" {
  run bash -c 'env HOME="$1" PRIVACY_GUARD_SKIP_JOURNAL=1 bash "$2" clean </dev/null' _ "$H" "$ROOT/security/scripts/privacy-guard.sh"
  [ "$status" -ne 0 ]
  [[ $output == *"without --yes"* ]]
  [ -f "$H/.zsh_history" ]
}

@test "status says nothing to remove on an empty home" {
  rm -rf "$H"
  mkdir -p "$H"
  run run_guard status
  [ "$status" -eq 0 ]
  [[ $output == *"nothing to remove"* ]]
}

@test "status --system never claims nothing to remove" {
  rm -rf "$H"
  mkdir -p "$H"
  run run_guard status --system
  [ "$status" -eq 0 ]
  [[ $output == *"system"* ]]
  [[ $output != *"nothing to remove"* ]]
}

@test "ignores XDG dirs outside HOME" {
  outside="$T/outside-cache"
  mkdir -p "$outside/thumbnails/normal"
  printf 'keep\n' >"$outside/thumbnails/normal/keep.png"
  run env HOME="$H" XDG_CACHE_HOME="$outside" PRIVACY_GUARD_SKIP_JOURNAL=1 \
    bash "$ROOT/security/scripts/privacy-guard.sh" clean --yes
  [ "$status" -eq 0 ]
  [ -f "$outside/thumbnails/normal/keep.png" ]
}

@test "ignores XDG paths that escape HOME with .." {
  outside="$T/escape-cache"
  mkdir -p "$outside/thumbnails/normal"
  printf 'keep\n' >"$outside/thumbnails/normal/keep.png"
  run env HOME="$H" XDG_CACHE_HOME="$H/../escape-cache" PRIVACY_GUARD_SKIP_JOURNAL=1 \
    bash "$ROOT/security/scripts/privacy-guard.sh" clean --yes
  [ "$status" -eq 0 ]
  [ -f "$outside/thumbnails/normal/keep.png" ]
}

@test "help keeps the safety line" {
  run bash "$ROOT/security/scripts/privacy-guard.sh" --help
  [ "$status" -eq 0 ]
  [[ $output == *"Never touches browser profiles"* ]]
}
