# shellcheck shell=bash
# provision/steps/22-login-shell.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 2.0 Login shell: zsh (the dotfiles' primary shell; kitty, Ghostty, Console
# and the rest start the login shell). Stage A sets it at useradd; other hosts
# may still be on bash. The opt-in zsh section (15-zsh.sh) sets it too.
if section_on shell || section_picked zsh; then
  # The stowed shell configs hook zoxide; a partial run that skipped packages
  # must fail here instead of silently leaving the cd/j jump disabled. With
  # --zsh, 15-zsh.sh already installed and checked it, so don't report twice.
  if section_on shell && ! section_picked zsh; then
    need_cmd zoxide "zoxide (shell config)" "packages/pacman.txt"
  fi
  if need_cmd zsh "zsh login shell"; then
    zsh_path="$(command -v zsh)"
    login_shell="$(getent passwd "$USER" | cut -d: -f7)"
    if [ "$(readlink -f "$login_shell")" != "$(readlink -f "$zsh_path")" ]; then
      if grep -qx "$zsh_path" /etc/shells; then
        run_step "Login shell → zsh" sudo usermod -s "$zsh_path" "$USER"
      else
        fail_step "$zsh_path is not in /etc/shells — login shell left as $login_shell"
      fi
    else
      skip_progress "Login shell → zsh"
    fi
    unset zsh_path login_shell
  fi
fi
