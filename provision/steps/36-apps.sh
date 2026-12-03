# shellcheck shell=bash
# provision/steps/36-apps.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

if section_on apps; then
  # 3.6 PhotoGIMP (Photoshop-like GIMP layout — optional)
  if [ -f "provision/scripts/install-photogimp.sh" ]; then
    run_step "PhotoGIMP setup" bash provision/scripts/install-photogimp.sh
  fi

  # 3.6a foxcage: Firefox in a rootless Podman container (pinned commit + SHA-256)
  if [ "${SKIP_FOXCAGE:-0}" = 1 ]; then
    echo "Skipping foxcage (SKIP_FOXCAGE=1)."
  elif ! need_cmd podman "foxcage"; then
    :
  elif [ -f "provision/scripts/install-foxcage.sh" ]; then
    run_step "foxcage install" bash provision/scripts/install-foxcage.sh
  fi
fi
