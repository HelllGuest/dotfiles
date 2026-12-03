# shellcheck shell=bash
# provision/steps/13-flatpak.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1.1 Install Flatpaks
if section_on flatpak && [ -f "provision/scripts/install-flatpaks.sh" ]; then
  echo "Installing flatpak packages..."
  run_step "Flatpak install" bash provision/scripts/install-flatpaks.sh
fi
