# shellcheck shell=bash
# provision/steps/12-profile.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1.05 Machine profile (hostname override, else hardware detect)
# Runs after pacman so thinkpad-p15 can enable nvidia-*.service and rebuild UKIs.
if section_on profile && [ -f "provision/scripts/apply-profile.sh" ]; then
  advance_progress "machine profile"
  bash provision/scripts/apply-profile.sh \
    || fail_step "Profile application failed (sudo / hardware setup) — see output above."
fi
