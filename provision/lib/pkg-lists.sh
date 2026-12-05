# shellcheck shell=bash
# pkg-lists.sh: read packages/*.txt the same way in install.sh and check.sh.
# Source it; needs REPO_ROOT. Comments ("# …", also inline) and blanks dropped.

# NO_AI_AUR_PACKAGES / no_ai (./install.sh --no-ai).
# shellcheck source=provision/lib/no-ai.sh
source "${BASH_SOURCE[0]%/*}/no-ai.sh"

# list_entries FILE: one entry per line.
list_entries() {
  sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$1"
}

# pacman_targets: packages/pacman.txt minus entries this host must not get.
# Opt-out env flags: MINIMAL_PACKAGES=1 (skips heavy toolchains/IDEs),
# SKIP_RE_TOOLS=1 (skips ghidra, JDKs, openssl-3).
pacman_targets() {
  local list skip_re="${SKIP_RE_TOOLS:-0}"
  [[ ${MINIMAL_PACKAGES:-0} == 1 ]] && skip_re=1
  list="$(list_entries "$REPO_ROOT/packages/pacman.txt")"
  # tuned-ppd provides+conflicts power-profiles-daemon; --noconfirm would
  # refuse the removal and abort the whole transaction.
  if pacman -Q tuned-ppd >/dev/null 2>&1; then
    list="$(grep -vx 'power-profiles-daemon' <<<"$list" || true)"
  fi
  # Stage A installs rustup (provides cargo/rustc), which conflicts with rust.
  if pacman -Q rustup >/dev/null 2>&1; then
    list="$(grep -vx 'rust' <<<"$list" || true)"
  fi
  if [[ $skip_re == 1 ]]; then
    list="$(grep -vxE 'ghidra|jdk-openjdk|jdk17-openjdk|openssl-3' <<<"$list" || true)"
  fi
  # shellcheck source=dmi.sh
  source "$REPO_ROOT/provision/lib/dmi.sh"
  if is_thinkpad_t14s; then
    # AMD T14s: no Intel iGPU.
    list="$(grep -vxE 'intel-media-driver|vulkan-intel' <<<"$list" || true)"
  fi
  if ! has_nvidia_gpu; then
    # No NVIDIA card: skip the Optimus stack + DKMS builds.
    list="$(grep -vxE 'nvidia-open-dkms|nvidia-prime|nvidia-utils|egl-wayland' <<<"$list" || true)"
  fi
  # Nothing left: print nothing (not one empty line, which would become a target).
  if [ -n "$list" ]; then
    printf '%s\n' "$list"
  fi
}

# aur_targets: packages/aur.txt minus opt-out heavy bundles.
# Opt-out env flags: MINIMAL_PACKAGES=1, SKIP_AI_IDES=1, SKIP_MOBILE_DEV=1;
# no_ai (--no-ai) drops the AI editors only (VSCodium stays).
aur_targets() {
  local list skip_ides="${SKIP_AI_IDES:-0}" skip_mobile="${SKIP_MOBILE_DEV:-0}"
  if [[ ${MINIMAL_PACKAGES:-0} == 1 ]]; then
    skip_ides=1
    skip_mobile=1
  fi
  list="$(list_entries "$REPO_ROOT/packages/aur.txt")"
  if [[ $skip_ides == 1 ]]; then
    list="$(grep -vxE 'vscodium-bin|cursor-bin|antigravity-ide' <<<"$list" || true)"
  fi
  if [[ $skip_mobile == 1 ]]; then
    list="$(grep -vx 'flutter-bin' <<<"$list" || true)"
  fi
  if no_ai; then
    list="$(grep -vxF -f <(printf '%s\n' "${NO_AI_AUR_PACKAGES[@]}") <<<"$list" || true)"
  fi
  if [ -n "$list" ]; then
    printf '%s\n' "$list"
  fi
}

# flatpak_targets: packages/flatpak.txt minus opt-out heavy bundles.
# Opt-out env flags: MINIMAL_PACKAGES=1, SKIP_MOBILE_DEV=1.
flatpak_targets() {
  local list skip_mobile="${SKIP_MOBILE_DEV:-0}"
  [[ ${MINIMAL_PACKAGES:-0} == 1 ]] && skip_mobile=1
  list="$(list_entries "$REPO_ROOT/packages/flatpak.txt")"
  if [[ $skip_mobile == 1 ]]; then
    list="$(grep -vx 'com.google.AndroidStudio' <<<"$list" || true)"
  fi
  if [ -n "$list" ]; then
    printf '%s\n' "$list"
  fi
}

# missing_pkgs: read names on stdin, print those pacman does not have installed.
missing_pkgs() {
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    pacman -Q "$p" >/dev/null 2>&1 || echo "$p"
  done
}

# install_pkgs PKG…: install a package batch the way 10-packages.sh does:
# -Syu first (a stale sync DB 404s rotated mirrors and aborts the transaction),
# then retry each missing target on its own. A failing target must not stop the
# rest: keep looping, then let the final missing check return nonzero. Uses
# sudo -A when SUDO_ASKPASS is set (install-re-extras.sh).
install_pkgs() {
  local -a pkgs=("$@") missing=() sudo_cmd=(sudo)
  local p
  ((${#pkgs[@]})) || return 0
  if [[ -n ${SUDO_ASKPASS:-} ]]; then sudo_cmd=(sudo -A); fi
  if "${sudo_cmd[@]}" pacman -Syu --needed --noconfirm -- "${pkgs[@]}"; then
    return 0
  fi
  echo "Batch failed — retrying one package at a time..."
  mapfile -t missing < <(printf '%s\n' "${pkgs[@]}" | missing_pkgs)
  for p in "${missing[@]}"; do
    "${sudo_cmd[@]}" pacman -S --needed --noconfirm -- "$p" \
      || echo "✗ pacman: could not install $p — sudo pacman -S $p" >&2
  done
  mapfile -t missing < <(printf '%s\n' "${pkgs[@]}" | missing_pkgs)
  if ((${#missing[@]})); then
    echo "✗ pacman: still missing: ${missing[*]}" >&2
    return 1
  fi
  return 0
}
