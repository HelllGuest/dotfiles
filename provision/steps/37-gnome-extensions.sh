# shellcheck shell=bash
# provision/steps/37-gnome-extensions.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

if section_on desktop; then
  # 3.7 Extension downloads: EGO Full pack + Caffeine + Dash2Dock, before enable
  if [ -f "desktop/scripts/fetch-gnome-extensions.sh" ]; then
    run_step "GNOME extension downloads" bash desktop/scripts/fetch-gnome-extensions.sh
  fi

  # 3.8 Enable GNOME Extensions (list in desktop/gnome/extensions.txt)
  if [ -f "desktop/scripts/install-extensions.sh" ]; then
    run_step "GNOME extensions" bash desktop/scripts/install-extensions.sh
  fi
fi
