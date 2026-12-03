# shellcheck shell=bash
# provision/steps/40-hardening.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

if section_on hardening; then
  # 4. Privacy Hardening (before health check so telemetry probes reflect final state)
  if [ -f "security/scripts/privacy-hardener.sh" ]; then
    advance_progress "privacy hardener"
    bash security/scripts/privacy-hardener.sh || fail_step "Privacy hardener failed."
  fi

  # 4.1 Ops hygiene: weekly paccache.timer + optional cache/flatpak prune
  # Full prune: default. Skip with SKIP_OPS_HYGIENE=1. usbguard/dnscrypt stay opt-in
  # (bash security/scripts/usbguard-setup.sh / bash security/scripts/dnscrypt-setup.sh).
  if [ "${SKIP_OPS_HYGIENE:-0}" != 1 ] && [ -f "security/scripts/ops-hygiene.sh" ]; then
    run_step "Ops hygiene" bash security/scripts/ops-hygiene.sh
  fi

  # 4.5 Tailscale + firewalld (tailscale is in pacman.txt; need_cmd fails if missing)
  if [ -f "security/scripts/firewalld-tailscale.sh" ] && need_cmd tailscale "Tailscale firewalld rules"; then
    run_step "Tailscale firewalld rules" bash security/scripts/firewalld-tailscale.sh
  fi
fi
