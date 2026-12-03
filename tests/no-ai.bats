#!/usr/bin/env bats
# ./install.sh --no-ai: the ai section, AI editors (AUR + stow configs), the
# AI/Ollama configure modules and the AI checks/syncs stay out, and the choice
# persists in a marker that later runs (check.sh, update, stow-only) honor.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  # The marker lives under XDG_STATE_HOME: never the real one.
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME NO_AI
  export XDG_STATE_HOME="$T/state" HOME="$T/home"
  MARKER="$XDG_STATE_HOME/dotfiles/no-ai"
  mkdir -p "$T/bin" "$HOME"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
}

# A copy of install.sh whose only step prints the selected sections and NO_AI.
setup_installer() {
  IR="$T/repo"
  mkdir -p "$IR/provision/lib" "$IR/provision/steps"
  cp "$ROOT/install.sh" "$IR/"
  cp "$ROOT"/provision/lib/{install-steps,progress,ui-menu,no-ai}.sh "$IR/provision/lib/"
  cat >"$IR/provision/steps/99-rec.sh" <<'EOF'
echo "SECTIONS=$(printf '%s' "$INSTALL_SECTIONS" | tr '\n' ,) NO_AI=${NO_AI:-}"
EOF
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/sudo"
  chmod +x "$T/bin/sudo"
}
# inst [VAR=VALUE…] [-- ARGS…]: run the installer copy without a tty.
inst() {
  local vars=()
  while (($#)) && [[ $1 != -- ]]; do
    vars+=("$1")
    shift
  done
  (($#)) && shift
  (cd "$IR" && env "${vars[@]}" PATH="$T/bin:$PATH" bash install.sh "$@" </dev/null 2>&1)
}

@test "--no-ai runs every default section but ai, and remembers the choice" {
  setup_installer
  run inst -- --no-ai
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *'SECTIONS=packages,profile,flatpak,fonts,stow,aur,shell,desktop,dev,apps,hardening,check NO_AI=1'* ]]
  [[ -e $MARKER ]]
}

@test "--no-ai keeps configure when CONFIGURE=1" {
  setup_installer
  run inst CONFIGURE=1 -- --no-ai
  echo "$output"
  [[ $output == *'SECTIONS=packages,'*',check,configure NO_AI=1'* ]]
}

@test "the marker keeps later runs AI-free, and --only ai is refused" {
  setup_installer
  mkdir -p "${MARKER%/*}" && : >"$MARKER"
  run inst -- --only dev
  echo "$output"
  [[ $status -eq 0 && $output == *'SECTIONS=dev NO_AI=1'* ]]
  run inst -- --only stow,ai
  echo "$output"
  [[ $status -eq 2 && $output == *'--only ai conflicts with --no-ai'* && $output != *SECTIONS=* ]]
  run inst -- --no-ai --only ai
  [[ $status -eq 2 ]]
}

@test "NO_AI=0 opts back in and forgets the marker" {
  setup_installer
  mkdir -p "${MARKER%/*}" && : >"$MARKER"
  run inst NO_AI=0 -- --only ai
  echo "$output"
  [[ $status -eq 0 && $output == *'SECTIONS=ai NO_AI=0'* && ! -e $MARKER ]]
}

@test "without --no-ai or a marker nothing changes" {
  setup_installer
  run inst -- --all
  echo "$output"
  [[ $status -eq 0 && $output == *'SECTIONS= NO_AI='* && ! -e $MARKER ]]
}

@test "AUR: --no-ai drops the AI editors only; the lists name real entries" {
  local all no p
  all="$(REPO_ROOT="$ROOT" bash -c 'source "$1"; aur_targets' _ "$ROOT/provision/lib/pkg-lists.sh")"
  no="$(NO_AI=1 REPO_ROOT="$ROOT" bash -c 'source "$1"; aur_targets' _ "$ROOT/provision/lib/pkg-lists.sh")"
  # shellcheck source=../provision/lib/no-ai.sh
  source "$ROOT/provision/lib/no-ai.sh"
  for p in "${NO_AI_AUR_PACKAGES[@]}"; do
    grep -qx "$p" <<<"$all"
    if grep -qx "$p" <<<"$no"; then return 1; fi
  done
  grep -qx vscodium-bin <<<"$no"
  [[ $(wc -l <<<"$all") -eq $(($(wc -l <<<"$no") + ${#NO_AI_AUR_PACKAGES[@]})) ]]
  for p in "${NO_AI_STOW_PACKAGES[@]}"; do [[ -d $ROOT/stow/$p ]]; done
}

@test "stow step leaves the AI editor configs out under --no-ai" {
  local r="$T/r" helpers
  mkdir -p "$r/provision/lib" "$r/stow/cursor/.config/Cursor" "$r/stow/a" "$HOME"
  cp "$ROOT/provision/lib/no-ai.sh" "$r/provision/lib/"
  printf 'remove_unmodified_skel() { :; }\nremove_stage_a_seeds() { :; }\nremove_app_templates() { :; }\n' >"$r/provision/lib/skel.sh"
  echo 1 >"$r/stow/cursor/.config/Cursor/settings.json"
  echo 2 >"$r/stow/a/.rc"
  helpers="source $(printf %q "$ROOT/provision/lib/install-steps.sh")"
  run env NO_AI=1 bash -c "cd $(printf %q "$r") && $helpers"'
run_step() { advance_progress "$1"; }
bash() { :; }
progress_line() { :; }
source "$1"
echo "FAILED=$INSTALL_FAILED"' _ "$ROOT/provision/steps/20-stow.sh"
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 && $output == *'cursor: AI editor config, left out (--no-ai)'* ]]
  [[ -L $HOME/.rc && ! -e $HOME/.config/Cursor ]]
}

@test "stow-only.sh honors the marker" {
  mkdir -p "${MARKER%/*}" "$T/skel" && : >"$MARKER"
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/systemctl"
  chmod +x "$T/bin/systemctl"
  run env SKEL_DIR="$T/skel" PATH="$T/bin:$PATH" bash "$ROOT/stow-only.sh"
  echo "$output"
  [[ $status -eq 0 && $output == *'antigravity: AI editor config, left out'* ]]
  [[ -L $HOME/.zshrc && ! -e $HOME/.config/Cursor && ! -e "$HOME/.config/Antigravity IDE" ]]
}

@test "configure.sh does not offer the AI or Ollama modules under --no-ai" {
  local c="$T/c" out
  mkdir -p "$c/provision/scripts" "$c/provision/lib"
  cp "$ROOT/provision/scripts/configure.sh" "$c/provision/scripts/"
  cp "$ROOT"/provision/lib/{dmi,progress,ui-menu,no-ai}.sh "$c/provision/lib/"
  # The checklist answers through a stand-in ui_checklist that lists its tags.
  printf '%s\n' 'ui_checklist() { shift; while (($# >= 3)); do echo "TAG $1" >&2; shift 3; done; return 1; }' >>"$c/provision/lib/ui-menu.sh"
  out="$(NO_AI=1 CONFIGURE_ONCE=1 CONFIGURE_UI=plain bash "$c/provision/scripts/configure.sh" 2>&1 </dev/null || true)"
  echo "$out"
  [[ $out == *'TAG SETUP_FIREWALLD'* && $out == *'TAG SETUP_THEMES'* ]]
  [[ $out != *'TAG SETUP_AI'* && $out != *'TAG SETUP_OLLAMA'* ]]
  out="$(CONFIGURE_ONCE=1 CONFIGURE_UI=plain bash "$c/provision/scripts/configure.sh" 2>&1 </dev/null || true)"
  [[ $out == *'TAG SETUP_AI'* && $out == *'TAG SETUP_OLLAMA'* ]]
}

@test "check.sh: the AI tooling section stands down under --no-ai" {
  run env NO_AI=1 bash -c 'source "$1"; source "$2"; echo AFTER' _ \
    "$ROOT/provision/lib/no-ai.sh" "$ROOT/scripts/check.d/20-ai-tooling.sh"
  echo "$output"
  [[ $output == *'AI tooling left out'* && $output != *'not installed (optional)'* && ${lines[-1]} == AFTER ]]
}

@test "update --full skips the AI rules and skills sync under --no-ai" {
  local a b
  a="$(extract_if_block "$ROOT/provision/scripts/post-update.sh" '^  if no_ai; then$')"
  b="$(extract_if_block "$ROOT/provision/scripts/post-update.sh" '^  if ! no_ai; then$')"
  printf '#!/bin/sh\necho "agentsync $*" >>"%s/calls.log"\n' "$T" >"$T/bin/agentsync"
  chmod +x "$T/bin/agentsync"
  run env NO_AI=1 PATH="$T/bin:$PATH" bash -c 'source "$1"; REPO_ROOT=/nonexistent; fail() { echo "FAIL $*"; }
'"$a"$'\n'"$b" _ "$ROOT/provision/lib/no-ai.sh"
  echo "$output"
  [[ $output == *'sync skipped (--no-ai)'* && $output != *FAIL* && ! -e $T/calls.log ]]
  run env PATH="$T/bin:$PATH" bash -c 'source "$1"; REPO_ROOT=/nonexistent; fail() { echo "FAIL $*"; }
'"$a" _ "$ROOT/provision/lib/no-ai.sh"
  [[ -e $T/calls.log ]]
}

@test "privacy-hardener creates no ~/.claude under --no-ai" {
  local blk
  blk="$(extract_if_block "$ROOT/security/scripts/privacy-hardener.sh" '^if no_ai && \[\[ ! -d \$\{HOME\}/\.claude \]\]; then$')"
  run env NO_AI=1 bash -c 'source "$1"; telemetry_ensure_claude_env() { mkdir -p "$HOME/.claude"; }
'"$blk" _ "$ROOT/provision/lib/no-ai.sh"
  echo "$output"
  [[ $output == *'skipped (--no-ai)'* && ! -e $HOME/.claude ]]
  run bash -c 'source "$1"; telemetry_ensure_claude_env() { mkdir -p "$HOME/.claude"; }
'"$blk" _ "$ROOT/provision/lib/no-ai.sh"
  [[ -d $HOME/.claude ]]
}

@test "a marker that cannot be written is a recorded failure" {
  setup_installer
  : >"$T/state-file"
  run inst XDG_STATE_HOME="$T/state-file" -- --no-ai --only dev
  echo "$output"
  [[ $status -eq 1 && $output == *'could not record --no-ai'* ]]
}

@test "check.sh: the stow dry-run ignores AI editor packages under --no-ai" {
  # A regular file where Cursor's config would link blocks that package.
  mkdir -p "$HOME/.config/Cursor/User"
  echo '{}' >"$HOME/.config/Cursor/User/settings.json"
  local run30='source "$1"; REPO_ROOT="$2"; check_fail() { echo "FAIL $*"; }; source "$3"'
  run env NO_AI=1 bash -c "$run30" _ "$ROOT/provision/lib/no-ai.sh" "$ROOT" "$ROOT/scripts/check.d/30-dotfile-links.sh"
  echo "$output"
  [[ $output != *'blocked by existing files'*cursor* ]]
  run bash -c "$run30" _ "$ROOT/provision/lib/no-ai.sh" "$ROOT" "$ROOT/scripts/check.d/30-dotfile-links.sh"
  [[ $output == *'blocked by existing files'*cursor* ]]
}

@test "check.sh --fix does not run agentsync under --no-ai" {
  local blk
  blk="$(extract_if_block "$ROOT/scripts/check.sh" '^  if no_ai; then$')"
  printf '#!/bin/sh\necho "agentsync $*" >>"%s/calls.log"\n' "$T" >"$T/bin/agentsync"
  chmod +x "$T/bin/agentsync"
  run env NO_AI=1 PATH="$T/bin:$PATH" bash -c 'source "$1"; REPO_ROOT=/nonexistent
'"$blk" _ "$ROOT/provision/lib/no-ai.sh"
  echo "$output"
  [[ $output == *'agentsync skipped (--no-ai)'* && ! -e $T/calls.log ]]
  run env PATH="$T/bin:$PATH" bash -c 'source "$1"; REPO_ROOT=/nonexistent
'"$blk" _ "$ROOT/provision/lib/no-ai.sh"
  [[ -e $T/calls.log ]]
}

@test "NO_AI accepts true/yes and false/no, and install.sh rejects anything else" {
  setup_installer
  run inst NO_AI=yes -- --only dev
  echo "$output"
  [[ $status -eq 0 && $output == *'SECTIONS=dev NO_AI=1'* && -e $MARKER ]]
  run inst NO_AI=false -- --only ai
  echo "$output"
  [[ $status -eq 0 && $output == *'SECTIONS=ai NO_AI=0'* && ! -e $MARKER ]]
  run inst NO_AI=maybe -- --only dev
  echo "$output"
  [[ $status -eq 2 && $output == *"NO_AI must be 1/true/yes or 0/false/no, not 'maybe'"* && $output != *SECTIONS=* ]]
}

@test "menu and checklist drop the ai item under --no-ai, keep it otherwise" {
  local fn
  fn="$(extract_range "$ROOT/install.sh" '^_menu_items\(\) \{$' '^}$')"
  run env NO_AI=1 bash -c 'source "$1"; '"$fn"'
_menu_items 2 core "Core" ai "AI" check "Check" | paste -sd,; _menu_items 3 dev "Dev" on ai "AI" on | paste -sd,' _ "$ROOT/provision/lib/no-ai.sh"
  echo "$output"
  [[ ${lines[0]} == 'core,Core,check,Check' && ${lines[1]} == 'dev,Dev,on' ]]
  run env NO_AI=0 bash -c 'source "$1"; '"$fn"'
_menu_items 2 core "Core" ai "AI" | paste -sd,' _ "$ROOT/provision/lib/no-ai.sh"
  [[ $output == 'core,Core,ai,AI' ]]
  # Both install.sh lists go through it.
  [[ $(grep -c 'mapfile -t _[a-z]* < <(_menu_items [23] ' "$ROOT/install.sh") == 2 ]]
}

# shell_env SHELL [VAR=VALUE…]: the AI proxy variables after sourcing the
# stowed .shell-exports in a fresh SHELL with the test HOME.
shell_env() {
  local sh=$1
  shift
  env -i HOME="$HOME" PATH="$PATH" XDG_STATE_HOME="$XDG_STATE_HOME" "$@" "$sh" -c \
    '. "$1"; printf "%s|%s|" "${ANTHROPIC_BASE_URL:-}" "${OPENAI_BASE_URL:-}"; typeset -f _headroom_apply_env >/dev/null && echo fn || echo nofn' \
    _ "$ROOT/stow/zsh/.shell-exports" 2>/dev/null
}

@test "shells set no AI proxy variables under --no-ai (bash and zsh)" {
  local sh
  for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    [[ $(shell_env "$sh") == 'http://127.0.0.1:8787|http://127.0.0.1:8787/v1|fn' ]]
    mkdir -p "${MARKER%/*}" && : >"$MARKER"
    [[ $(shell_env "$sh") == '||nofn' ]]
    [[ $(shell_env "$sh" NO_AI=0) == 'http://127.0.0.1:8787|'* ]]
    rm -f "$MARKER"
    [[ $(shell_env "$sh" NO_AI=yes) == '||nofn' ]]
  done
}
