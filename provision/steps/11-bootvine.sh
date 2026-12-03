# shellcheck shell=bash
# provision/steps/11-bootvine.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1.04 Boot screen (bootvine): stage 2 + shutdown only. No sd-bootvine initrd
# hook, so the LUKS unlock prompt stays the stock sd-encrypt flow.
# bootvine-shutdown.service has its own [Install] (no Also=), enable both.
if section_on packages; then
  if pacman -Q bootvine >/dev/null 2>&1; then
    run_step "bootvine enable" sudo systemctl enable bootvine.service bootvine-shutdown.service
  else
    fail_step "bootvine not installed (packages/pacman.txt) — boot screen not enabled"
  fi
fi
