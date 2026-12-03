# shellcheck shell=bash
# provision/steps/30-gnome-session.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 3. Restore GNOME session (dconf + extensions + tablet handler)
if section_on desktop; then
  # Extensions are fetched + enabled once, at 3.7/3.8 (failures recorded there).
  run_step "GNOME session setup" env SKIP_GNOME_EXTENSIONS=1 bash desktop/scripts/gnome-session-setup.sh

  run_step "Location setup" bash security/scripts/location-setup.sh

  # 3.0 GNOME Console (kgx app settings only — shortcuts in desktop/gnome/dconf/user.conf)
  run_step "GNOME Console setup" bash desktop/scripts/gnome-console-setup.sh

  # 3.2 GDM login screen (Wayland, greeter dconf, udev)
  run_step "GDM setup" bash desktop/scripts/gdm-setup.sh

  # 3.2a Theme: stock Adwaita. Cleans leftover greeter hooks once.
  # Needs a GNOME login session. Opt out: SKIP_THEME=1 (headless VM).
  if [ "${SKIP_THEME:-0}" = 1 ]; then
    echo "Skipping theme setup (SKIP_THEME=1)."
    skip_progress "Theme setup"
  else
    run_step "Theme setup" bash desktop/scripts/theme-setup.sh
  fi

  # 3.2b Terminal/CLI rice (Contour wrapper, fastfetch logos, htop, bat/fzf,
  # GNOME accent + Text Editor). Re-stows rice packages; applies gruvbox defaults.
  # Opt out: SKIP_RICE=1 (headless / no sudo pacman for rice deps).
  if [ "${SKIP_RICE:-0}" = 1 ]; then
    echo "Skipping terminal rice (SKIP_RICE=1)."
    skip_progress "Terminal rice"
  else
    run_step "Terminal rice" bash desktop/scripts/rice-setup.sh
  fi
fi
