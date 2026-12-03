#!/usr/bin/env bats
# scripts/fmt.sh: shfmt runs only on changed shell scripts, using .editorconfig.

setup() {
  if ! command -v shfmt >/dev/null 2>&1; then
    [[ ${CI:-} != true ]] || {
      echo "shfmt is required in CI"
      return 1
    }
    skip "shfmt not installed"
  fi
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
  R="$T/repo"
  mkdir -p "$R/scripts"
  cp "$ROOT/scripts/fmt.sh" "$R/scripts/"
  cp "$ROOT/.editorconfig" "$ROOT/.shfmt-version" "$R/"
  UGLY=$'if true; then\n    echo  hi\nfi'
  PRETTY=$'if true; then\n  echo hi\nfi'
  printf '%s\n' "$UGLY" >"$R/old.sh"    # unformatted but untouched: must be left alone
  printf '%s\n' "$UGLY" >"$R/notes.txt" # not a shell file
  git -C "$R" init -q
  git -C "$R" add -A
  commit init
  # One path per is_shell pattern: each must also get .editorconfig's 2-space style.
  SHELL_PATHS=(
    new.sh
    "dir é/sp ace.sh"
    tests/new.bats
    ai/rules/bin/agentsync
    ai/rules/git-hooks/pre-commit
    stow/git/.config/git/templates/hooks/pre-push
  )
}

commit() { git -C "$R" -c user.name=t -c user.email=t@t commit -qm "$1"; }
fmt() { (cd "$R" && bash scripts/fmt.sh "$@"); }
put() { mkdir -p "$R/$(dirname "$1")" && printf '%s\n' "$2" >"$R/$1"; }
# Changed files: every shell pattern (staged), plus files fmt.sh must ignore.
change_files() {
  local p
  for p in "${SHELL_PATHS[@]}"; do put "$p" "$UGLY"; done
  git -C "$R" add -- "${SHELL_PATHS[@]}"
  put scratch.sh "$UGLY" # untracked: never listed or rewritten
  printf '%s\n' "$UGLY" >>"$R/notes.txt"
}

@test "a clean tree passes --check and lists nothing" {
  fmt --check
  [[ -z $(fmt --list) ]]
}

@test "changed shell files are listed and fail --check; others are ignored" {
  change_files
  run fmt --list
  echo "$output"
  [[ $(sort <<<"$output") == "$(printf '%s\n' "${SHELL_PATHS[@]}" | sort)" ]]
  run fmt --check
  [[ $status -ne 0 ]]
}

@test "formatting applies .editorconfig to changed files only" {
  change_files
  fmt
  local p
  for p in "${SHELL_PATHS[@]}"; do
    [[ $(cat "$R/$p") == "$PRETTY" ]] || {
      echo "$p not formatted: $(cat "$R/$p")"
      return 1
    }
  done
  [[ $(cat "$R/old.sh") == "$UGLY" ]]
  [[ $(cat "$R/scratch.sh") == "$UGLY" ]]
  [[ $(tail -n 3 "$R/notes.txt") == "$UGLY" ]]
  fmt --check
}

@test ".bats files are parsed as bats (@test is not plain shell)" {
  put tests/case.bats $'@test "x" {\n    run  true\n}'
  git -C "$R" add tests/case.bats
  fmt
  [[ $(cat "$R/tests/case.bats") == $'@test "x" {\n  run true\n}' ]]
}

@test "--staged judges the index, not the working copy" {
  put staged.sh "$UGLY"
  git -C "$R" add staged.sh
  put staged.sh "$PRETTY"
  [[ $(fmt --list --staged) == staged.sh ]]
  run fmt --check --staged
  [[ $status -ne 0 ]]
  git -C "$R" add staged.sh
  put staged.sh "$UGLY"
  fmt --check --staged
}

@test "a missing shfmt is an error, not a silent pass" {
  local c
  put changed.sh "$PRETTY" # with nothing to check, shfmt is not needed
  git -C "$R" add changed.sh
  mkdir "$T/nobin"
  for c in bash git dirname mktemp rm sed; do ln -s "$(command -v "$c")" "$T/nobin/$c"; done
  run bash -c 'cd "$1" && PATH="$2" bash scripts/fmt.sh --check' _ "$R" "$T/nobin"
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "a shfmt other than the pinned one warns locally and fails in CI" {
  echo v0.0.0 >"$R/.shfmt-version"
  # Formatting is clean, so only the version can fail.
  put pin.sh "$PRETTY"
  git -C "$R" add pin.sh
  CI='' run fmt --check
  echo "$output"
  [[ $status -eq 0 && $output == *'differs from pinned v0.0.0'* ]]
  CI=true run fmt --check
  [[ $status -eq 1 ]]
}

@test "an unknown base or option exits 2 (with usage)" {
  run fmt --check no-such-rev
  [[ $status -eq 2 ]]
  run fmt --bogus
  echo "$output"
  [[ $status -eq 2 && $output == *--staged* ]]
}
