# shellcheck shell=bash
# provision/steps/39-configure.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 3.9 Stage B configurator (firewalld / ollama / labs / rice) — opt-in.
# Default: print hint only (Stage A already seeds firewalld drop). Force with
# CONFIGURE=1; skip with SKIP_CONFIGURE=1. Headless: CONFIGURE_UI=plain.
# Runs after stow (containers storage.conf, starship), fnm (node/npm
# for SETUP_AI) and the extension pass, so its modules find what they build on.
if section_on configure && [ "${SKIP_CONFIGURE:-0}" != 1 ] && [ -f provision/scripts/configure.sh ]; then
  if [ "${CONFIGURE:-0}" = 1 ] || [ "${CONFIGURE:-}" = Y ]; then
    if [ ! -t 0 ] && [ -z "${CONFIGURE_UI:-}" ] && [ "${UI:-}" != "zenity" ]; then
      export CONFIGURE_UI=plain
    elif [ -n "${UI:-}" ] && [ -z "${CONFIGURE_UI:-}" ]; then
      export CONFIGURE_UI="$UI"
    fi
    # One checklist pass then continue install (no interactive menu loop).
    CONFIGURE_ONCE=1 bash provision/scripts/configure.sh \
      || fail_step "configure.sh failed — see module output above."
  elif [ -t 0 ]; then
    echo "Stage B modules: run  bash provision/scripts/configure.sh  (or CONFIGURE=1 ./install.sh)"
  fi
fi
