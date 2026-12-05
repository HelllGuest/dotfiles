#!/usr/bin/env bash
# bootstrap-aur.sh — install paru when no AUR helper is present

set -euo pipefail

if command -v paru >/dev/null 2>&1 || command -v yay >/dev/null 2>&1; then
  exit 0
fi

echo "No AUR helper (yay/paru) — bootstrapping paru..."

# shellcheck source=../lib/pkg-lists.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/pkg-lists.sh"
install_pkgs base-devel git \
  || {
    echo "✗ base-devel/git not installed" >&2
    exit 1
  }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# paru is Rust. A rustup host (Stage A) needs a default toolchain first, or
# makepkg accepts rustup as cargo and then fails in build().
# shellcheck source=../lib/rust-toolchain.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/rust-toolchain.sh"
if command -v rustup >/dev/null 2>&1; then
  ensure_rust_toolchain || {
    echo "rustup has no working toolchain (rustup default stable)" >&2
    exit 1
  }
fi

git clone --depth 1 https://aur.archlinux.org/paru.git "$tmp/paru"
# shellcheck disable=SC2164
cd "$tmp/paru"
makepkg -si --noconfirm

command -v paru >/dev/null 2>&1 || {
  echo "paru bootstrap failed" >&2
  exit 1
}
echo "✓ paru installed"
