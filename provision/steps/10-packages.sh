# shellcheck shell=bash
# provision/steps/10-packages.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 1. Install packages (before machine profile — NVIDIA/Optimus needs nvidia-* present)
if section_on packages; then
  if [ -f "packages/pacman.txt" ]; then
    advance_progress "pacman packages"
    echo "Installing pacman packages..."
    REPO_ROOT="$PWD"
    # shellcheck source=provision/lib/pkg-lists.sh
    source provision/lib/pkg-lists.sh
    mapfile -t pkgs < <(pacman_targets)
    # Older dotfiles built AUR bootvine-git: same files as official bootvine and
    # no conflicts= metadata, so installing bootvine would abort the whole
    # transaction ("conflicting files"). Swap it out first.
    if pacman -Q bootvine-git >/dev/null 2>&1 && printf '%s\n' "${pkgs[@]}" | grep -qx 'bootvine'; then
      echo "Replacing AUR bootvine-git with the official bootvine package..."
      if ! sudo pacman -R --noconfirm bootvine-git; then
        # Keep bootvine out of the batch so the conflict cannot abort it.
        fail_step "could not remove bootvine-git, bootvine not installed (sudo pacman -R bootvine-git && sudo pacman -S bootvine)"
        mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | grep -vx 'bootvine')
      fi
    fi
    if [ "${#pkgs[@]}" -gt 0 ]; then
      # -Syu: installing from a stale sync db is a partial upgrade on Arch and
      # 404s on rotated mirrors (one bad target aborts the whole batch).
      if ! sudo pacman -Syu --needed --noconfirm -- "${pkgs[@]}"; then
        echo "Batch install failed — retrying one package at a time..."
        mapfile -t missing < <(printf '%s\n' "${pkgs[@]}" | missing_pkgs)
        for p in "${missing[@]}"; do
          sudo pacman -S --needed --noconfirm -- "$p" \
            || fail_step "pacman: could not install $p — sudo pacman -S $p"
        done
      fi
    fi
    unset pkgs missing p
    # A kernel upgrade removes the running kernel's modules: later steps that
    # load one (fuse-overlayfs for podman, zram, libvirt) fail until a reboot.
    if [ ! -d "${DOTFILES_MODULES_ROOT:-}/usr/lib/modules/$(uname -r)" ]; then
      fail_step "Kernel upgraded during this run (running $(uname -r) has no modules left): reboot, then re-run ./install.sh — module-loading steps below may fail until then"
    fi
  fi
fi
