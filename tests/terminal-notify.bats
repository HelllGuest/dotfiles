#!/usr/bin/env bats
# Command-finished notifications in every terminal: native (focus-aware) in
# kitty / Ghostty / Console, shell notify-send fallback everywhere else, never both.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FUNCS="$ROOT/stow/zsh/.shell-functions"
}

need_shell() { command -v "$1" >/dev/null || skip "$1 not installed"; }

# probe SHELL TERMINAL [VAR=value…]: "fallback" when the shell hook would send
# the notification, "off" when the terminal does it natively. The terminal is
# the shell's parent process: a bash binary named after it (comm = file name)
# runs the shell under test (the trailing ':' stops bash from exec'ing the
# shell in its place).
probe() {
  local sh=$1 term=$2
  shift 2
  [[ -e $BATS_TEST_TMPDIR/$term ]] || ln -s "$(command -v bash)" "$BATS_TEST_TMPDIR/$term"
  env -i HOME="$HOME" PATH="$PATH" WAYLAND_DISPLAY=wayland-0 "$@" "$BATS_TEST_TMPDIR/$term" -c \
    '"$1" -c '\''autoload -Uz add-zsh-hook 2>/dev/null; source "$0" >/dev/null 2>&1
     _has() { [ "$1" = notify-send ] || command -v "$1" >/dev/null 2>&1; }
     _cmd_notify_supported && echo fallback || echo off'\'' "$2"; :' _ "$sh" "$FUNCS"
}

# expect_notify SHELL: native terminals get no shell duplicate; everything else
# (including tmux and an inherited KITTY_WINDOW_ID) gets the shell hook.
expect_notify() {
  local sh=$1
  [[ $(probe "$sh" kitty) == off ]]
  [[ $(probe "$sh" ghostty) == off ]]
  [[ $(probe "$sh" kgx) == off ]] # Console notifies natively via vte.sh
  [[ $(probe "$sh" kgx TMUX=/t) == fallback ]]
  [[ $(probe "$sh" alacritty) == fallback ]]
  [[ $(probe "$sh" alacritty KITTY_WINDOW_ID=3) == fallback ]]
}

# keeps_status SHELL: $? survives _cmd_notify_end (starship / VTE read it afterwards).
keeps_status() {
  run "$1" -c 'autoload -Uz add-zsh-hook 2>/dev/null; source "$1" >/dev/null 2>&1
    (exit 7); _cmd_notify_end; echo $?' _ "$FUNCS"
  echo "$output"
  [[ $output == 7 ]]
}

# bash_rc ENV… -- COMMAND: COMMAND in an interactive bash using the repo's .bashrc.
bash_rc() {
  local envs=()
  while [[ $1 != -- ]]; do
    envs+=("$1")
    shift
  done
  env -i HOME="$HOME" PATH="$PATH" TERM=xterm-256color "${envs[@]}" \
    bash --rcfile "$ROOT/stow/bash/.bashrc" -i -c "$2" 2>/dev/null
}

need_vte() { [[ -r /etc/profile.d/vte.sh ]] || skip "/etc/profile.d/vte.sh not installed"; }

@test "kitty notifies on command finish when unfocused" {
  grep -qE '^notify_on_cmd_finish unfocused ' "$ROOT/stow/kitty/.config/kitty/kitty.conf"
  # notify_on_cmd_finish needs shell integration.
  grep -qx 'shell_integration enabled' "$ROOT/stow/kitty/.config/kitty/kitty.conf"
}

@test "ghostty notifies on command finish when unfocused" {
  grep -qx 'notify-on-command-finish = unfocused' "$ROOT/stow/ghostty/.config/ghostty/config"
  grep -qE '^notify-on-command-finish-action = .*(^|,)notify' "$ROOT/stow/ghostty/.config/ghostty/config"
}

@test "the shell loads vte.sh (Console notifications need vte.shell.postexec)" {
  grep -q '/etc/profile.d/vte.sh' "$FUNCS"
}

@test "dconf allows notifications for every supported terminal" {
  local app
  for app in kitty com-mitchellh-ghostty org-gnome-console alacritty org-contourterminal-contour; do
    grep -qx "\[org/gnome/desktop/notifications/application/$app\]" "$ROOT/desktop/gnome/dconf/user.conf" \
      || {
        echo "missing: $app"
        return 1
      }
  done
}

@test "bash: native terminals notify, others use the shell hook" {
  expect_notify bash
}

@test "zsh: native terminals notify, others use the shell hook" {
  need_shell zsh
  expect_notify zsh
}

@test "bash: _cmd_notify_end keeps the command's status" {
  keeps_status bash
}

@test "zsh: _cmd_notify_end keeps the command's status" {
  need_shell zsh
  keeps_status zsh
}

@test "bash: _update_terminal_cwd keeps the command's status" {
  run bash_rc -- '(exit 4); _update_terminal_cwd >/dev/null; echo $?'
  echo "$output"
  [[ ${lines[-1]} == 4 ]]
}

@test "bash in VTE: VTE's precmd runs first, the rest is kept" {
  need_vte
  run bash_rc VTE_VERSION=8401 -- 'printf "%s|" "${PROMPT_COMMAND[@]}"'
  echo "$output"
  local r=${lines[-1]}
  # With bash-preexec (atuin's bash init) the notify hook sits in precmd_functions.
  if [[ $r == *__bp_install* ]]; then
    [[ $r == __vte_precmd\|* && $r == *__vte_osc7\| ]]
  else
    [[ $r == __vte_precmd\|*_cmd_notify_end*\|__vte_osc7\| ]]
  fi
}

# vte.sh 0.84 reports "$?" after `local errsv=$?` (always 0); both shells must
# report the command's real status to VTE.
@test "bash: VTE gets the command's real exit status" {
  need_vte
  run bash_rc VTE_VERSION=8401 -- '(exit 3); __vte_precmd'
  echo "${output//$'\e'/^[}"
  [[ $output == *'vte.shell.postexec=3'* ]]
}

@test "zsh: VTE gets the command's real exit status" {
  need_vte
  need_shell zsh
  run env VTE_VERSION=8401 TERM=xterm-256color zsh -f -i -c \
    'autoload -Uz add-zsh-hook; source "$1"; (exit 3); __vte_precmd' _ "$FUNCS"
  echo "${output//$'\e'/^[}"
  [[ $output == *'vte.shell.postexec=3'* ]]
}
