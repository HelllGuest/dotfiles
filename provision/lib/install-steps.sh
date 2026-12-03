# shellcheck shell=bash
# install-steps.sh — Stage B step helpers and run state. Sourced by install.sh
# before provision/steps/*.sh, and by tests that run a single step.
# Run state is read by install.sh and provision/steps/*.sh (not visible here).
# shellcheck disable=SC2034

# Every failed step sets this (the run continues); exit 1 at the end if set.
# Only explicit opt-outs (SKIP_*=1 or menu/section selection) skip a step.
INSTALL_FAILED=0
INSTALL_FAIL_REASONS=()
: "${INSTALL_SECTIONS:=}"
section_on() {
  [[ -z "$INSTALL_SECTIONS" ]] && return 0
  printf '%s\n' "$INSTALL_SECTIONS" | grep -qx "$1"
}
# section_picked NAME: NAME was selected explicitly (--only, a menu preset or
# the checklist). Opt-in sections gate on it, so a full run leaves them out.
section_picked() {
  [[ -n "$INSTALL_SECTIONS" ]] && section_on "$1"
}
fail_step() {
  if [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-} != dumb ]]; then
    printf '\e[1;31m✗ %s\e[0m\n' "$1"
  else
    echo "$1"
  fi
  INSTALL_FAILED=1
  INSTALL_FAIL_REASONS+=("$1")
}

# Progress bars (provision/lib/progress.sh, next to this file).
# shellcheck source=provision/lib/progress.sh
# Pure parameter expansion (no dirname): tests source this under a minimal PATH.
source "${BASH_SOURCE[0]%/*}/progress.sh"
# Bar total; install.sh replaces it with count_progress_steps for the run.
INSTALL_STEP=0
INSTALL_STEPS=45

# count_progress_steps STEP…: run_step / advance_progress sites in the steps
# whose section is selected (conditionals inside a step leave headroom). A
# step's gate is its first top-level `if section_on A || section_picked B …`.
count_progress_steps() {
  local f gate fn sec on n=0
  for f; do
    gate="$(grep -m1 -E '^if section_(on|picked) ' "$f")"
    on=1
    if [[ -n $gate ]]; then
      on=0
      while read -r fn sec; do
        "section_$fn" "$sec" && on=1
      done < <(grep -oE 'section_(on|picked) [a-z]+' <<<"$gate" | sed 's/^section_//')
    fi
    if ((on)); then
      n=$((n + $(grep -cE '^[[:space:]]*(run_step|advance_progress) "' "$f")))
    fi
  done
  echo "$((n > 0 ? n : 1))"
}

# Tick the Stage B bar without wrapping a command (pacman/stow/profile/…).
advance_progress() {
  local label="$1"
  INSTALL_STEP=$((INSTALL_STEP + 1))
  progress_line "$INSTALL_STEP" "$INSTALL_STEPS" "$label"
}

# skip_progress LABEL: tick for a run_step that an opt-out (SKIP_*) or an
# already-done check left out, so a clean run still ends at N/N. Not counted
# by count_progress_steps: it stands in for the run_step it replaces.
skip_progress() {
  advance_progress "$1 (skipped)"
}

# run_step LABEL CMD...: a failing step is recorded (exit 1 at the end) and the
# run continues, so one broken step never silently drops the others.
run_step() {
  local label="$1"
  shift
  advance_progress "$label"
  "$@" || fail_step "$label failed — re-run: $*"
}
# need_cmd CMD LABEL [SOURCE]: a missing prerequisite is a failure, not a
# reason to skip quietly. SOURCE names where CMD should have come from.
need_cmd() {
  command -v "$1" >/dev/null 2>&1 && return 0
  fail_step "$2 not installed: '$1' missing (${3:-packages/pacman.txt} install failed?)"
  return 1
}
NODE_SRC="Node 22 via fnm, step 2.1"
