# shellcheck shell=bash
# provision/steps/50-check.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 5. Final Health Check
if section_on check; then
  advance_progress "health check"
  bash scripts/check.sh \
    || fail_step "Health check reported failures (✗) — see output above."

  run_step "Config validation" bash scripts/validate-configs.sh
fi
