# shellcheck shell=bash
# provision/steps/25-zram.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 2.3 Materialize zram config (early-boot safe; not a $HOME symlink)
if section_on shell && [ -f "system/scripts/zram-setup.sh" ]; then
  run_step "zram setup" bash system/scripts/zram-setup.sh
fi
