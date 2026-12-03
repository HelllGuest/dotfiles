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
  run_step "zsh packages" sudo pacman -S --needed --noconfirm "${ZSH_PACKAGES[@]}"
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
