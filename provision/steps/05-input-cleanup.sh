# shellcheck shell=bash
# provision/steps/05-input-cleanup.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# Legacy touchpad udev/inhibit cleanup (if present from older dotfiles)
if section_on packages && [ -f "desktop/scripts/cleanup-input-overrides.sh" ]; then
  run_step "Input override cleanup" bash desktop/scripts/cleanup-input-overrides.sh
fi
