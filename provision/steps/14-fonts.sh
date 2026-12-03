# shellcheck shell=bash
# provision/steps/14-fonts.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1.2 Install Fonts
if section_on fonts && [ -f "provision/scripts/install-fonts.sh" ]; then
  run_step "Font install" bash provision/scripts/install-fonts.sh
fi
