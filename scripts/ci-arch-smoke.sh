#!/usr/bin/env bash
# ci-arch-smoke.sh SRC: Arch-container smoke test (CI arch-container job, make ci-arch).
# Run as root inside a throwaway archlinux container: installs deps, copies SRC
# to a fresh user's home and runs stow, ai-rules, validate-configs, drift and
# both uninstall passes as that user.
set -euo pipefail

src="${1:?usage: ci-arch-smoke.sh SRC}"
[[ $EUID -eq 0 ]] || {
  echo "ci-arch-smoke: run as root inside a container" >&2
  exit 1
}
# Refuse a real host: this installs packages and creates a user.
[[ -e /.dockerenv || -e /run/.containerenv ]] || {
  echo "ci-arch-smoke: not inside a container; refusing" >&2
  exit 1
}

pacman -Syu --noconfirm --needed bash git git-delta jq starship stow diffutils findutils
useradd -m ci
cp -a "$src" /home/ci/dotfiles
chown -R ci:ci /home/ci/dotfiles
su - ci -c '
  set -euo pipefail
  cd ~/dotfiles
  # Local runs copy a working tree: drop gitignored local overrides (no-op in CI).
  git clean -fdXq
  bash ./stow-only.sh
  : > ~/.gitconfig
  bash ai/rules/install.sh
  bash scripts/validate-configs.sh
  bash scripts/check.sh --drift
  bash ./uninstall.sh --dry-run
  bash ./uninstall.sh --yes
'
