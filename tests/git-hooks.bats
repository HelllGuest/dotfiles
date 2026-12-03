#!/usr/bin/env bats
# Global git hooks (core.hooksPath) run in every repo, including untrusted
# clones: repo-defined code may only run where the user set hooks.trusted
# (local config, never cloned) or, for the inventory hook, in ~/dotfiles.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  HOOKS="$ROOT/ai/rules/git-hooks"
  T="$BATS_TEST_TMPDIR"
  export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 HOME="$T/home"
  mkdir -p "$T/bin" "$HOME"
  # Stand-in for npm: running the repo's "lint" script = repo code execution.
  printf '#!/bin/sh\necho ran >"%s/npm-ran"\nexit 0\n' "$T" >"$T/bin/npm"
  chmod +x "$T/bin/npm"
}

# pre_push REPO: run the pre-push hook in REPO (npm stub first on PATH).
pre_push() { (cd "$1" && PATH="$T/bin:/usr/bin:/bin" bash "$HOOKS/pre-push" origin x </dev/null 2>&1); }
# A repo whose package.json has a lint script.
npm_repo() {
  git init -q "$1"
  printf '{"scripts":{"lint":"x"}}\n' >"$1/package.json"
}
# pre_commit REPO: run the pre-commit hook in REPO.
pre_commit() { (cd "$1" && bash "$HOOKS/pre-commit" 2>&1); }
# A repo with a stow inventory whose list-stow-files.sh records that it ran.
inventory_repo() {
  git init -q "$1"
  mkdir -p "$1/stow" "$1/scripts"
  : >"$1/all_stow_files.txt"
  printf '#!/bin/sh\necho ran >"%s/inv-ran"\n' "$T" >"$1/scripts/list-stow-files.sh"
}
need_shell_tools() {
  command -v shfmt >/dev/null 2>&1 && command -v shellcheck >/dev/null 2>&1 \
    || skip "shfmt and shellcheck are required"
}
# ~/dotfiles with fmt.sh and a staged x.sh holding CONTENT.
dotfiles_with_script() {
  local d="$HOME/dotfiles"
  inventory_repo "$d"
  printf '\n' >"$d/all_stow_files.txt" # matches the stub inventory's empty output
  cp "$ROOT/scripts/fmt.sh" "$d/scripts/"
  cp "$ROOT/.editorconfig" "$d/"
  printf '%s' "$1" >"$d/x.sh"
  git -C "$d" add x.sh
}

@test "hooks parse and the git templates match the kit" {
  local h
  for h in pre-push pre-commit commit-msg prepare-commit-msg; do bash -n "$HOOKS/$h"; done
  cmp -s "$HOOKS/pre-push" "$ROOT/stow/git/.config/git/templates/hooks/pre-push"
  cmp -s "$HOOKS/prepare-commit-msg" "$ROOT/stow/git/.config/git/templates/hooks/prepare-commit-msg"
}

@test "pre-push in an untrusted repo: never runs repo scripts, never blocks" {
  npm_repo "$T/evil"
  run pre_push "$T/evil"
  echo "$output"
  [[ $status -eq 0 ]]
  [[ ! -e $T/npm-ran ]]
  [[ $output == *'checks skipped (untrusted repo'* ]]
}

@test "pre-push runs the checks in a trusted repo" {
  npm_repo "$T/evil"
  git -C "$T/evil" config --local hooks.trusted true
  pre_push "$T/evil" || true
  [[ -e $T/npm-ran ]]
}

@test "pre-push treats an invalid hooks.trusted value as untrusted" {
  npm_repo "$T/evil"
  git -C "$T/evil" config --local hooks.trusted yes-please
  pre_push "$T/evil" || true
  [[ ! -e $T/npm-ran ]]
}

@test "pre-push stays silent in a repo with nothing to check" {
  git init -q "$T/plain"
  run pre_push "$T/plain"
  echo "$output"
  [[ $status -eq 0 && -z $output ]]
}

@test "pre-commit runs the inventory script only in ~/dotfiles or trusted repos" {
  inventory_repo "$T/evil"
  pre_commit "$T/evil" || true
  [[ ! -e $T/inv-ran ]]
  inventory_repo "$HOME/dotfiles"
  pre_commit "$HOME/dotfiles" || true
  [[ -e $T/inv-ran ]]
  rm "$T/inv-ran"
  git -C "$T/evil" config --local hooks.trusted true
  pre_commit "$T/evil" || true
  [[ -e $T/inv-ran ]]
}

@test "pre-commit blocks when the inventory script fails, without touching the inventory" {
  inventory_repo "$T/repo"
  git -C "$T/repo" config --local hooks.trusted true
  printf '#!/bin/sh\nexit 3\n' >"$T/repo/scripts/list-stow-files.sh"
  printf 'stow/x/f\n' >"$T/repo/all_stow_files.txt"
  mkdir -p "$T/repo/stow/x"
  : >"$T/repo/stow/x/f"
  git -C "$T/repo" add stow
  run pre_commit "$T/repo"
  echo "$output"
  [[ $status -ne 0 ]]
  [[ $(cat "$T/repo/all_stow_files.txt") == stow/x/f ]]
  run bash -c 'git -C "$1" diff --cached --name-only | grep -qx all_stow_files.txt' _ "$T/repo"
  [[ $status -eq 1 ]]
}

@test "pre-commit blocks a staged unformatted script and passes a formatted one" {
  need_shell_tools
  dotfiles_with_script $'if true; then\n    echo  hi\nfi\n'
  run pre_commit "$HOME/dotfiles"
  [[ $status -ne 0 ]]
  printf 'if true; then\n  echo hi\nfi\n' >"$HOME/dotfiles/x.sh"
  git -C "$HOME/dotfiles" add x.sh
  run pre_commit "$HOME/dotfiles"
  echo "$output"
  [[ $status -eq 0 ]]
}

@test "pre-commit lints the staged content, not the fixed working copy" {
  need_shell_tools
  # SC2034 (unused variable) in the staged content blocks.
  dotfiles_with_script $'unused=1\n'
  run pre_commit "$HOME/dotfiles"
  [[ $status -ne 0 ]]
  printf 'echo ok\n' >"$HOME/dotfiles/x.sh"
  run pre_commit "$HOME/dotfiles"
  [[ $status -ne 0 ]]
  git -C "$HOME/dotfiles" add x.sh
  run pre_commit "$HOME/dotfiles"
  echo "$output"
  [[ $status -eq 0 ]]
}

@test "commit-msg strips AI attribution trailers but keeps other 'Generated with' lines" {
  cat >"$T/msg" <<'MSG'
feat(ai): wire gemini bridge

Generated with protoc 28.0

Co-authored-by: Gemini <gemini@google.com>
Generated by: Google AI
Generated with Gemini CLI
MSG
  bash "$HOOKS/commit-msg" "$T/msg" >/dev/null
  cat "$T/msg"
  [[ $(cat "$T/msg") == $'feat(ai): wire gemini bridge\n\nGenerated with protoc 28.0' ]]
}

@test "prepare-commit-msg adds the branch prefix and keeps the verbose diff" {
  git init -q -b feat/NX-42-auth "$T/pm-repo"
  cat >"$T/msg" <<'MSG'

# Please enter the commit message
# ------------------------ >8 ------------------------
# Do not modify or remove the line above.
diff --git a/foo b/foo
+hello
MSG
  (cd "$T/pm-repo" && bash "$HOOKS/prepare-commit-msg" "$T/msg" "")
  cat "$T/msg"
  [[ $(head -1 "$T/msg") == "feat(NX-42): auth" ]]
  grep -qx 'diff --git a/foo b/foo' "$T/msg"
  grep -qx '+hello' "$T/msg"
}
