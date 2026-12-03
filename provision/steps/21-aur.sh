# shellcheck shell=bash
# provision/steps/21-aur.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 2.05 AUR after system-setup so paru/makepkg see x86-64-v3 flags
if section_on aur && [ -f "provision/scripts/install-aur.sh" ]; then
  echo "Installing AUR packages..."
  run_step "AUR install" bash provision/scripts/install-aur.sh
fi
