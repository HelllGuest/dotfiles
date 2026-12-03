# shellcheck shell=bash
# provision/steps/33-git.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 3.3 Git global config (identity, hooks, signing). Noninteractive when
# stdin is not a TTY or GIT_SETUP_NONINTERACTIVE=1 (applies defaults).
if section_on dev; then
  if [ -f "desktop/scripts/git-setup.sh" ]; then
    run_step "Git setup" bash desktop/scripts/git-setup.sh
  fi

  # 3.4 Neovim (lazy.nvim, treesitter parsers)
  if [ -f "desktop/scripts/nvim-setup.sh" ]; then
    run_step "Neovim setup" bash desktop/scripts/nvim-setup.sh
  fi
fi
