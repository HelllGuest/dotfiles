# shellcheck shell=bash
# no-ai.sh: the "no AI tooling" opt-out (./install.sh --no-ai), shared by
# install.sh, its steps, stow-only.sh, check.sh, post-update.sh and the
# package lists. Source it; no other dependencies.
#
# The choice persists in a marker file, so later runs (check.sh, make update,
# ./stow-only.sh, a plain ./install.sh) keep leaving AI out. NO_AI in the
# environment wins over the marker: NO_AI=1 (true/yes) opts out for that run,
# NO_AI=0 (false/no) opts back in (install.sh then removes the marker).
# stow/zsh/.shell-exports repeats this rule (shells cannot source the repo).

# Stow packages that only configure AI editors.
NO_AI_STOW_PACKAGES=(cursor antigravity)
# AUR packages that are AI editors (read by aur_targets in pkg-lists.sh).
# shellcheck disable=SC2034
NO_AI_AUR_PACKAGES=(cursor-bin cursor-cli antigravity-ide antigravity-cli claude-code)

no_ai_marker() {
  printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/no-ai"
}

# no_ai_env: 0 when NO_AI says "on", 1 for "off", 2 when unset, 3 when it is
# neither (install.sh rejects that; elsewhere it counts as unset).
no_ai_env() {
  case ${NO_AI:-} in
    '') return 2 ;;
    1 | [Tt]rue | TRUE | [Yy]es | YES | [Yy]) return 0 ;;
    0 | [Ff]alse | FALSE | [Nn]o | NO | [Nn]) return 1 ;;
    *) return 3 ;;
  esac
}

# no_ai: AI tooling is opted out (NO_AI on, or the marker unless NO_AI is off).
no_ai() {
  local rc=0
  no_ai_env || rc=$?
  case $rc in
    0) return 0 ;;
    1) return 1 ;;
  esac
  [[ -e "$(no_ai_marker)" ]]
}

# no_ai_stow_skip PKG: PKG is an AI-only stow package and AI is opted out.
no_ai_stow_skip() {
  local p
  no_ai || return 1
  for p in "${NO_AI_STOW_PACKAGES[@]}"; do
    [[ $p == "$1" ]] && return 0
  done
  return 1
}
