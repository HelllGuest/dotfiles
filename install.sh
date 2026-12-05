#!/bin/bash

# Arch GNOME Rice Installer
# Run from a GNOME session terminal after first login (Stage B in README).
# dconf, extension enable, and gsettings steps need an active user session.
#
# Interactive TTY opens a TUI menu (dialog/whiptail/plain) so you can run
# everything, pick sections, or use a preset. Non-TTY or --all runs full install.

# Ensure we are in the repo root
cd "$(dirname "$0")" || exit 1

# Stow targets $HOME; makepkg/AUR refuse root. Never sudo ./install.sh.
if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
  echo "error: run as your desktop user, not root (sudo ./install.sh stows into /root)" >&2
  exit 1
fi

# Ensure user-local tool paths are on PATH on fresh first-boot bash sessions
for _p in "$HOME/.opencode/bin" "$HOME/.npm-global/bin" "${PNPM_HOME:-$HOME/.local/share/pnpm}" "$HOME/go/bin" "$HOME/.cargo/bin" "$HOME/.local/bin"; do
  case ":$PATH:" in
    *":$_p:"*) ;;
    *) export PATH="$_p:$PATH" ;;
  esac
done
unset _p

# ── Sections & CLI / Menu selection ──────────────────────────────────────
INSTALL_DEFAULT_SECTIONS=(packages profile flatpak fonts stow aur shell desktop dev ai apps hardening check)
INSTALL_ALL_SECTIONS=("${INSTALL_DEFAULT_SECTIONS[@]}" zsh configure)
# no_ai (--no-ai / NO_AI / the marker an earlier --no-ai left).
# shellcheck source=provision/lib/no-ai.sh
source provision/lib/no-ai.sh

# _menu_items FIELDS ITEM…: menu or checklist items (FIELDS words each), one
# word per line, without the ai item when AI is opted out.
_menu_items() {
  local n=$1 i
  shift
  for ((i = 1; i <= $#; i += n)); do
    no_ai && [[ ${!i} == ai ]] && continue
    printf '%s\n' "${@:i:n}"
  done
}

install_usage() {
  cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Run interactively on a TTY to open the TUI menu, or pass flags for GUI / selective runs.
Non-TTY sessions (CI / headless VM) run the full default install automatically.

Options:
  --menu           Open interactive menu (default on interactive TTY)
  --all, -y        Run all default sections non-interactively
  --tui            Force terminal TUI (dialog / whiptail)
  --gui, --zenity  Force GNOME GUI dialogs (zenity)
  --plain          Force plain text prompts
  --only LIST      Run only comma-separated sections (repeatable; no menu)
  --skip LIST      Run default sections except comma-separated ones (repeatable; no menu)
  --minimal        Skip heavy IDE/mobile/RE package bundles (MINIMAL_PACKAGES=1)
  --zsh            Minimal shell only: zsh, plugins, prompt & CLI rice (= --only zsh)
  --no-ai          No AI tooling: drops the ai section, AI editors (Cursor, Antigravity)
                   and their configs, and the AI/Ollama configure modules; remembered
                   for later runs, check.sh and make update (NO_AI=0 opts back in)
  --list           List available section names and exit
  -h, --help       Show this help and exit

Environment:
  INSTALL_ALL=1    Same as --all (CLI --gui/--tui/--plain still open menu)
  INSTALL_UI=...   plain|tui|dialog|whiptail|gui|zenity
  INSTALL_PAUSE=1 / GIT_SETUP_NONINTERACTIVE=1
  MINIMAL_PACKAGES=1 / SKIP_AI_IDES=1 / SKIP_MOBILE_DEV=1 / SKIP_RE_TOOLS=1
  SKIP_THEME=1 / SKIP_RICE=1 / SKIP_OLLAMA=1 / SKIP_FOXCAGE=1 / SKIP_OPS_HYGIENE=1
  CONFIGURE=1 / SKIP_CONFIGURE=1
  NO_AI=1|true|yes (same as --no-ai) / NO_AI=0|false|no (opt back in after --no-ai)
EOF
}

install_list_sections() {
  cat <<'EOF'
packages   Pacman packages (pacman.txt), input cleanup, bootvine
profile    Machine hardware profile (apply-profile.sh)
flatpak    Flatpak apps (packages/flatpak.txt)
fonts      Fonts (provision/scripts/install-fonts.sh)
stow       Dotfiles stow + /etc system configs + user timers
aur        AUR packages (packages/aur.txt)
shell      zsh login shell, Node 22 (fnm), atuin history, zram
zsh        Minimal shell: zsh + its tools, plugins, prompt & CLI rice configs [opt-in]
desktop    GNOME session, location, Console, GDM, theme, terminal rice, extensions
dev        Git global config + Neovim plugins/treesitter
ai         AI & RE stack (skills, Headroom, agents, ghidra-cli, Obscura/BLA, Ollama)
apps       Optional apps (PhotoGIMP, foxcage)
configure  Stage B configurator (firewalld, labs, detonate, rice) [opt-in]
hardening  Privacy hardener, ops hygiene, Tailscale firewalld
check      Health check (check.sh) + config validation
EOF
}

_install_valid_section() {
  local s
  for s in "${INSTALL_ALL_SECTIONS[@]}"; do
    [[ $s == "$1" ]] && return 0
  done
  return 1
}

INSTALL_MODE="auto"
INSTALL_CLI_MODE=0
INSTALL_CLI_ALL=0
INSTALL_CLI_MENU=0
INSTALL_UI="${INSTALL_UI:-}"
INSTALL_ONLY=""
INSTALL_ONLY_SET=0
INSTALL_SKIP=""
INSTALL_SKIP_SET=0
INSTALL_SECTIONS=""

if [[ ${INSTALL_ALL:-0} == 1 ]]; then
  INSTALL_MODE="all"
fi

while (($#)); do
  case "$1" in
    --menu)
      INSTALL_MODE="menu"
      INSTALL_CLI_MODE=1
      INSTALL_CLI_MENU=1
      ;;
    --all | -y)
      INSTALL_MODE="all"
      INSTALL_CLI_MODE=1
      INSTALL_CLI_ALL=1
      ;;
    --gui | --zenity)
      INSTALL_UI="gui"
      ((INSTALL_CLI_MODE == 0)) && INSTALL_MODE="menu"
      ;;
    --tui)
      INSTALL_UI="tui"
      ((INSTALL_CLI_MODE == 0)) && INSTALL_MODE="menu"
      ;;
    --plain)
      INSTALL_UI="plain"
      ((INSTALL_CLI_MODE == 0)) && INSTALL_MODE="menu"
      ;;
    --only)
      [[ $# -ge 2 ]] || {
        echo "install.sh: --only requires a comma-separated list" >&2
        exit 2
      }
      INSTALL_ONLY="${INSTALL_ONLY:+$INSTALL_ONLY,}$2"
      INSTALL_ONLY_SET=1
      INSTALL_MODE="filter"
      INSTALL_CLI_MODE=1
      shift
      ;;
    --only=*)
      INSTALL_ONLY="${INSTALL_ONLY:+$INSTALL_ONLY,}${1#--only=}"
      INSTALL_ONLY_SET=1
      INSTALL_MODE="filter"
      INSTALL_CLI_MODE=1
      ;;
    --skip)
      [[ $# -ge 2 ]] || {
        echo "install.sh: --skip requires a comma-separated list" >&2
        exit 2
      }
      INSTALL_SKIP="${INSTALL_SKIP:+$INSTALL_SKIP,}$2"
      INSTALL_SKIP_SET=1
      INSTALL_MODE="filter"
      INSTALL_CLI_MODE=1
      shift
      ;;
    --skip=*)
      INSTALL_SKIP="${INSTALL_SKIP:+$INSTALL_SKIP,}${1#--skip=}"
      INSTALL_SKIP_SET=1
      INSTALL_MODE="filter"
      INSTALL_CLI_MODE=1
      ;;
    --minimal) export MINIMAL_PACKAGES=1 ;;
    --no-ai) NO_AI=1 ;;
    --zsh)
      set -- --only=zsh "${@:2}"
      continue
      ;;
    --list)
      install_list_sections
      exit 0
      ;;
    -h | --help)
      install_usage
      exit 0
      ;;
    *)
      echo "install.sh: unknown option '$1' (try --help)" >&2
      exit 2
      ;;
  esac
  shift
done

_nai=0
no_ai_env || _nai=$?
if ((_nai == 3)); then
  echo "install.sh: NO_AI must be 1/true/yes or 0/false/no, not '$NO_AI'" >&2
  exit 2
fi
unset _nai
if ((INSTALL_CLI_ALL && INSTALL_CLI_MENU)); then
  echo "install.sh: use either --all or --menu, not both" >&2
  exit 2
fi
if ((INSTALL_ONLY_SET && INSTALL_SKIP_SET)); then
  echo "install.sh: use either --only or --skip, not both" >&2
  exit 2
fi
if (((INSTALL_ONLY_SET || INSTALL_SKIP_SET) && (INSTALL_CLI_ALL || INSTALL_CLI_MENU))); then
  echo "install.sh: --only/--skip cannot be combined with --all or --menu" >&2
  exit 2
fi

if ((INSTALL_ONLY_SET)); then
  IFS=',' read -r -a _req <<<"$INSTALL_ONLY"
  _chosen=()
  for _s in "${_req[@]}"; do
    [[ -z $_s ]] && continue
    if ! _install_valid_section "$_s"; then
      echo "install.sh: unknown section '$_s' (run ./install.sh --list)" >&2
      exit 2
    fi
    _seen=0
    for _e in "${_chosen[@]}"; do [[ $_e == "$_s" ]] && _seen=1; done
    ((_seen == 0)) && _chosen+=("$_s")
  done
  if [[ ${#_chosen[@]} -eq 0 ]]; then
    echo "install.sh: --only list is empty" >&2
    exit 2
  fi
  INSTALL_SECTIONS="$(printf '%s\n' "${_chosen[@]}")"
  if printf '%s\n' "$INSTALL_SECTIONS" | grep -qx 'configure'; then
    CONFIGURE=1
    SKIP_CONFIGURE=0
  fi
  unset _req _chosen _s _e _seen
elif ((INSTALL_SKIP_SET)); then
  IFS=',' read -r -a _sk <<<"$INSTALL_SKIP"
  _sk_valid=()
  for _s in "${_sk[@]}"; do
    [[ -z $_s ]] && continue
    if ! _install_valid_section "$_s"; then
      echo "install.sh: unknown section '$_s' (run ./install.sh --list)" >&2
      exit 2
    fi
    _sk_valid+=("$_s")
  done
  if [[ ${#_sk_valid[@]} -eq 0 ]]; then
    echo "install.sh: --skip list is empty" >&2
    exit 2
  fi
  _base=("${INSTALL_DEFAULT_SECTIONS[@]}")
  if [[ ${CONFIGURE:-0} == 1 || ${CONFIGURE:-} == Y ]]; then
    _base+=(configure)
  fi
  _chosen=()
  for _d in "${_base[@]}"; do
    _drop=0
    for _s in "${_sk_valid[@]}"; do
      [[ $_d == "$_s" ]] && _drop=1
    done
    ((_drop == 0)) && _chosen+=("$_d")
  done
  if [[ ${#_chosen[@]} -eq 0 ]]; then
    echo "install.sh: nothing left to run after --skip" >&2
    exit 0
  fi
  INSTALL_SECTIONS="$(printf '%s\n' "${_chosen[@]}")"
  unset _sk _sk_valid _base _chosen _d _s _drop
elif [[ $INSTALL_MODE == menu || ($INSTALL_MODE == auto && ((-t 0 && -t 1) || $INSTALL_UI == gui || $INSTALL_UI == zenity)) ]]; then
  # shellcheck source=provision/lib/ui-menu.sh
  source provision/lib/ui-menu.sh
  ui_init "$INSTALL_UI" "Dotfiles Installer · Stage B" "INSTALL_UI" || exit 1
  trap ui_theme_cleanup EXIT
  ui_theme_init
  # shellcheck disable=SC2034 # consumed by ui_menu in lib/ui-menu.sh
  DEFAULT_MENU_ITEM="custom"

  while true; do
    mapfile -t _items < <(_menu_items 2 \
      custom "Custom install — pick sections (checklist)" \
      full "Full install — all standard sections" \
      core "Core system (packages, profile, stow, shell, dev, check)" \
      zsh "Minimal shell (zsh, plugins, prompt & CLI rice configs)" \
      desktop "Dotfiles & desktop (stow, desktop, dev, check; packages assumed)" \
      ai "AI & RE stack (aur, ai, check; packages assumed)" \
      configure "Stage B modules (configure.sh: firewalld, labs, rice)" \
      check "Health check & config validation only" \
      quit "Quit")
    _pick="$(ui_menu "Choose what to install" "${_items[@]}")" || _pick="quit"
    # shellcheck disable=SC2034 # consumed by ui_menu in lib/ui-menu.sh
    DEFAULT_MENU_ITEM="$_pick"
    case "$_pick" in
      custom)
        mapfile -t _rows < <(_menu_items 3 \
          packages "Pacman packages (pacman.txt), input cleanup, bootvine" on \
          profile "Machine hardware profile (apply-profile.sh)" on \
          flatpak "Flatpak apps (packages/flatpak.txt)" on \
          fonts "Fonts (provision/scripts/install-fonts.sh)" on \
          stow "Dotfiles stow + /etc system configs + user timers" on \
          aur "AUR packages (packages/aur.txt)" on \
          shell "zsh login shell, Node 22 (fnm), atuin history, zram" on \
          zsh "Minimal shell: zsh + its tools, plugins, prompt & CLI rice configs" off \
          desktop "GNOME session, location, Console, GDM, theme, terminal rice, extensions" on \
          dev "Git global config + Neovim plugins/treesitter" on \
          ai "AI & RE stack (skills, Headroom, agents, ghidra-cli, Obscura/BLA, Ollama)" on \
          apps "Optional apps (PhotoGIMP, foxcage)" on \
          configure "Stage B configurator (firewalld, labs, detonate, rice)" off \
          hardening "Privacy hardener, ops hygiene, Tailscale firewalld" on \
          check "Health check (check.sh) + config validation" on)
        if _sel="$(UI_CANCEL_LABEL=Back ui_checklist "Select sections to run" "${_rows[@]}")"; then
          _valid=()
          _bad=()
          while IFS= read -r _s; do
            [[ -z $_s ]] && continue
            if _install_valid_section "$_s"; then
              _seen=0
              for _e in "${_valid[@]}"; do [[ $_e == "$_s" ]] && _seen=1; done
              ((_seen == 0)) && _valid+=("$_s")
            else
              _bad+=("$_s")
            fi
          done <<<"$_sel"
          if [[ ${#_bad[@]} -gt 0 ]]; then
            ui_msg "Unknown section(s): ${_bad[*]}"
            unset _sel _valid _bad _s _e _seen
            continue
          fi
          if [[ ${#_valid[@]} -eq 0 ]]; then
            ui_msg "No sections selected."
            unset _sel _valid _bad _s _e _seen
            continue
          fi
          INSTALL_SECTIONS="$(printf '%s\n' "${_valid[@]}")"
          if printf '%s\n' "$INSTALL_SECTIONS" | grep -qx 'configure'; then
            CONFIGURE=1
            # shellcheck disable=SC2034 # read by provision/steps/39-configure.sh
            SKIP_CONFIGURE=0
          fi
          unset _sel _valid _bad _s _e _seen
          break
        fi
        ;;
      full)
        INSTALL_SECTIONS=""
        break
        ;;
      core)
        INSTALL_SECTIONS="$(printf '%s\n' packages profile stow shell dev check)"
        break
        ;;
      zsh)
        INSTALL_SECTIONS="zsh"
        break
        ;;
      desktop)
        INSTALL_SECTIONS="$(printf '%s\n' stow desktop dev check)"
        break
        ;;
      ai)
        INSTALL_SECTIONS="$(printf '%s\n' aur ai check)"
        break
        ;;
      configure)
        ui_theme_cleanup
        CONFIGURE_UI="$UI" CONFIGURE_FROM_INSTALL=1 bash provision/scripts/configure.sh
        _rc=$?
        if ((_rc == 0)); then
          ui_theme_init
          continue
        fi
        if [[ ${INSTALL_PAUSE:-0} == 1 && -t 0 ]]; then
          read -r -p "Press Enter to close..." _
        fi
        exit "$_rc"
        ;;
      check)
        INSTALL_SECTIONS="check"
        break
        ;;
      quit | *)
        ui_theme_cleanup
        echo "Installation cancelled."
        exit 0
        ;;
    esac
  done
  unset _pick _items _rows
fi

# --no-ai, or the marker an earlier --no-ai left: drop the ai section from
# whatever was selected. Steps and the scripts they run read NO_AI themselves.
if no_ai; then
  export NO_AI=1
  if ((INSTALL_ONLY_SET)) && printf '%s\n' "$INSTALL_SECTIONS" | grep -qx ai; then
    echo "install.sh: --only ai conflicts with --no-ai (NO_AI=0 ./install.sh opts back in)" >&2
    exit 2
  fi
  if [[ -z $INSTALL_SECTIONS ]]; then
    INSTALL_SECTIONS="$(printf '%s\n' "${INSTALL_DEFAULT_SECTIONS[@]}")"
    if [[ ${CONFIGURE:-0} == 1 || ${CONFIGURE:-} == Y ]]; then
      INSTALL_SECTIONS+=$'\nconfigure'
    fi
  fi
  _kept=()
  while IFS= read -r _s; do
    [[ -n $_s && $_s != ai ]] && _kept+=("$_s")
  done <<<"$INSTALL_SECTIONS"
  INSTALL_SECTIONS="$(printf '%s\n' "${_kept[@]}")"
  unset _kept _s
  if [[ -z $INSTALL_SECTIONS ]]; then
    echo "install.sh: nothing left to run without the ai section (--no-ai)"
    exit 0
  fi
  echo "○ AI tooling left out (--no-ai; NO_AI=0 ./install.sh adds it back)"
fi

# Step helpers and run state (INSTALL_FAILED, section_on, run_step, …).
# shellcheck source=provision/lib/install-steps.sh
source provision/lib/install-steps.sh

# Remember --no-ai for later runs (check.sh, make update, stow-only.sh);
# NO_AI=0 forgets it. Recorded when the run starts: a run that then fails
# (sudo, a step) still keeps the choice.
if [[ ${NO_AI:-} == 1 ]]; then
  if ! { mkdir -p "$(dirname "$(no_ai_marker)")" && : >"$(no_ai_marker)"; }; then
    fail_step "could not record --no-ai in $(no_ai_marker): later check.sh / update runs will not know"
  fi
elif [[ -n ${NO_AI:-} ]]; then
  export NO_AI=0
fi
if [[ ${NO_AI:-} == 0 && -e "$(no_ai_marker)" ]]; then
  rm -f -- "$(no_ai_marker)" || fail_step "could not remove $(no_ai_marker): AI stays opted out"
fi

# Stage B steps, in file order. Each is sourced into this shell (shared
# helpers, globals and cwd) and gates itself with section_on. A missing steps
# dir must not end in "Installation complete!", and a step that does not parse
# is a recorded failure (the others still run).
shopt -s nullglob
_steps=(provision/steps/[0-9][0-9]-*.sh)
shopt -u nullglob
if ((${#_steps[@]} == 0)); then
  echo "error: no Stage B steps in provision/steps/ (incomplete checkout?)" >&2
  exit 1
fi
INSTALL_STEPS="$(count_progress_steps "${_steps[@]}")"

echo "Starting installation..."
if [[ -n "$INSTALL_SECTIONS" ]]; then
  echo "Selected sections: $(printf '%s' "$INSTALL_SECTIONS" | tr '\n' ' ')"
fi
progress_banner "Stage B · $(ui_bar 0 20) 0/${INSTALL_STEPS}"

SUDO_KEEPALIVE_PID=""
_install_cleanup() {
  if declare -F ui_theme_cleanup >/dev/null 2>&1; then
    ui_theme_cleanup
  fi
  if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
    pkill -P "$SUDO_KEEPALIVE_PID" 2>/dev/null
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
    wait "$SUDO_KEEPALIVE_PID" 2>/dev/null
  fi
}
trap _install_cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

_install_needs_sudo() {
  local s
  for s in packages profile flatpak fonts zsh stow aur shell desktop dev ai apps configure hardening; do
    section_on "$s" && return 0
  done
  return 1
}

# Authenticate once and keep sudo alive for the whole run: AUR builds take
# long enough for a later sudo prompt to time out unattended, which used to
# drop every built AUR package without installing it.
if _install_needs_sudo; then
  if ! sudo -v; then
    if [[ -t 2 && -z ${NO_COLOR:-} && ${TERM:-} != dumb ]]; then
      printf '\e[1;31m✗ sudo authentication failed — install.sh needs sudo.\e[0m\n' >&2
    else
      echo "sudo authentication failed — install.sh needs sudo." >&2
    fi
    exit 1
  fi
  # stderr off: the cleanup trap kills its sleep, which bash reports as
  # "Terminated  sleep 50" on the way out.
  (while kill -0 "$$" 2>/dev/null; do
    sudo -n -v
    sleep 50
  done) 2>/dev/null &
  SUDO_KEEPALIVE_PID=$!
fi

for _step in "${_steps[@]}"; do
  if ! bash -n "$_step"; then
    fail_step "Stage B step $_step has a syntax error — not run"
    continue
  fi
  # shellcheck source=/dev/null
  source "$_step"
done
unset _step _steps

if [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-} != dumb ]]; then
  _IC_R=$'\e[1;31m' _IC_G=$'\e[1;32m' _IC_0=$'\e[0m'
else
  _IC_R='' _IC_G='' _IC_0=''
fi
if [ "$INSTALL_FAILED" -ne 0 ]; then
  printf '%sInstallation finished with failures:%s\n' "$_IC_R" "$_IC_0"
  for _r in "${INSTALL_FAIL_REASONS[@]}"; do
    printf '  %s-%s %s\n' "$_IC_R" "$_IC_0" "$_r"
  done
  unset _r
  if [[ ${INSTALL_PAUSE:-0} == 1 && -t 0 ]]; then
    read -r -p "Press Enter to close..." _
  fi
  exit 1
fi

printf '%sInstallation complete!%s\n' "$_IC_G" "$_IC_0"
if [[ ${INSTALL_PAUSE:-0} == 1 && -t 0 ]]; then
  read -r -p "Press Enter to close..." _
fi
