# shellcheck shell=bash
# provision/steps/20-stow.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 2. Setup symlinks using Stow or Fallback
# system-setup.sh installs /etc/makepkg.conf.d/zz-x86-64-v3.conf before AUR builds.
if section_on stow; then
  STOW_CMD="stow"
  if ! command -v stow >/dev/null 2>&1; then
    echo "GNU Stow not found. Using minimal-stow fallback..."
    STOW_CMD="scripts/minimal-stow.sh"
    chmod +x "$STOW_CMD"
  fi

  advance_progress "stow dotfiles"
  echo "Applying dotfiles..."
  bash "$REPO_ROOT/scripts/ensure-local-bin.sh"
  mkdir -p "$HOME/.config" "$HOME/.local/bin"
  # shellcheck source=provision/lib/skel.sh
  source provision/lib/skel.sh
  remove_unmodified_skel "$PWD/stow"
  remove_stage_a_seeds "$PWD/stow" || fail_step "Stage A ~/.zshrc not cleared — stow will refuse the zsh package"
  remove_app_templates "$PWD/stow"
  # shellcheck source=provision/lib/no-ai.sh
  source provision/lib/no-ai.sh
  # From the repo root (no cd): an exit here would end install.sh unrecorded.
  for dir in stow/*/; do
    dir=${dir#stow/}
    dir=${dir%/}
    if no_ai_stow_skip "$dir"; then
      echo "○ $dir: AI editor config, left out (--no-ai)"
      continue
    fi
    echo "Processing $dir..."
    if [ "$STOW_CMD" == "stow" ]; then
      stow -d stow -R -t "$HOME" "$dir" \
        || fail_step "stow failed for package: $dir"
    else
      "$STOW_CMD" "stow/$dir" "$HOME" \
        || fail_step "minimal-stow failed for package: $dir"
    fi
  done
  echo "Installing system/etc as root-owned files (system/scripts/system-setup.sh — /etc must not symlink into \$HOME)."
  bash system/scripts/system-setup.sh || fail_step "System setup failed (sudo required)."
  # User units shipped by stow packages (stow links them; nothing enabled them).
  # daemon-reload first: the manager has not seen the freshly linked unit file.
  run_step "tmp-semgrep-cleanup.timer" bash -c \
    'systemctl --user daemon-reload && systemctl --user enable --now tmp-semgrep-cleanup.timer'
fi
