# shellcheck shell=bash
# provision/steps/15-zsh.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1.5 Minimal shell, opt-in (./install.sh --zsh or --only zsh): zsh, the tools
# its config hooks (prompt, history, fzf, zoxide, eza, bat, LS_COLORS) and their
# stow packages, without the full package list, the other stow packages or
# /etc. 22-login-shell.sh and 24-atuin.sh then run for this section too. A full
# run covers all of it in packages/stow/shell, so it leaves this step out.
# git: zinit and its plugins clone themselves on the first zsh start (needs
# network), and a repo unpacked from an archive brings no git along.
if section_picked zsh; then
  ZSH_PACKAGES=(zsh git stow fzf eza bat zoxide starship atuin fastfetch btop vivid)
  ZSH_STOW_PACKAGES=(zsh starship atuin fastfetch btop)
  # shellcheck source=provision/lib/pkg-lists.sh
  source provision/lib/pkg-lists.sh
  advance_progress "zsh packages"
  # install_pkgs is a shell function: run_step's generic "re-run: install_pkgs …"
  # hint is not runnable, so name the actual installer invocation instead.
  install_pkgs "${ZSH_PACKAGES[@]}" \
    || fail_step "zsh packages failed — re-run: ./install.sh --zsh"
  # Same -Syu caveat as 10-packages.sh: a kernel upgrade removes the running
  # modules, and 25-zram.sh below loads one.
  if [ ! -d "${DOTFILES_MODULES_ROOT:-}/usr/lib/modules/$(uname -r)" ]; then
    fail_step "Kernel upgraded during this run (running $(uname -r) has no modules left): reboot, then re-run ./install.sh"
  fi
  # A batch that lost zoxide must not leave the section looking green: the zsh
  # config hooks it for `cd`/`j`.
  need_cmd zoxide "zoxide (zsh cd hook)" "zsh packages step"
  advance_progress "zsh configs"
  if need_cmd stow "zsh configs" "zsh packages step"; then
    # Only the Stage A seeds: /etc/skel has no file these packages replace,
    # and remove_unmodified_skel would drop skel copies for unstowed ones.
    # shellcheck source=provision/lib/skel.sh
    source provision/lib/skel.sh
    remove_stage_a_seeds "$PWD/stow" || fail_step "Stage A ~/.zshrc not cleared — stow will refuse the zsh package"
    mkdir -p "$HOME/.config"
    for _pkg in "${ZSH_STOW_PACKAGES[@]}"; do
      stow -d stow -R -t "$HOME" "$_pkg" \
        || fail_step "stow failed for package: $_pkg (an existing file in the way? move it aside)"
    done
    unset _pkg
  fi
  unset ZSH_PACKAGES ZSH_STOW_PACKAGES
fi
