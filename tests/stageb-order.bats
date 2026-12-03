#!/usr/bin/env bats
# Stage B ordering and first-boot edge cases: Rust toolchain on a rustup host
# (paru), configure.sh after what its modules need, one extension pass, user
# unit reload, and the headless VM harness.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  # install.sh with its lib and steps inlined in run order.
  I="$T/install-expanded.sh"
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  stageb_source "$ROOT" >"$I"
}

# line TEXT [FILE]: number of the first line containing TEXT (fails if none).
line() {
  local n
  n="$(grep -n -m1 -F -- "$1" "${2:-$I}" | cut -d: -f1)"
  [[ -n $n ]] || {
    echo "not found in ${2:-install.sh}: $1" >&2
    return 1
  }
  echo "$n"
}
# before A B [FILE]: the first A comes before the first B.
before() {
  local a b
  a="$(line "$1" "${3:-$I}")" && b="$(line "$2" "${3:-$I}")" || return 1
  ((a < b)) || {
    echo "'$1' (line $a) must come before '$2' (line $b)"
    return 1
  }
}

# Stub cargo/rustup: cargo works only once a default toolchain is set.
setup_rust() {
  mkdir -p "$T/bin"
  cat >"$T/bin/cargo" <<EOF
#!/bin/sh
[ -f "$T/default-set" ] && { echo "cargo 1.0"; exit 0; }
echo "error: rustup could not choose a version of cargo to run" >&2; exit 1
EOF
  cat >"$T/bin/rustup" <<EOF
#!/bin/sh
echo "rustup \$*" >>"$T/rustup.log"
[ "\$1 \$2" = "default stable" ] && : >"$T/default-set"
EOF
  chmod +x "$T/bin/"*
  # shellcheck source=../provision/lib/rust-toolchain.sh
  source "$ROOT/provision/lib/rust-toolchain.sh"
}

# network-dns-setup.sh with a stub nmcli that fails with NM_ERR (auth|other)
# unless run via the stub sudo, which logs to $T/nm.log.
setup_nmcli() {
  mkdir -p "$T/bin"
  cat >"$T/bin/nmcli" <<'STUB'
#!/bin/sh
if [ "$1" = "-t" ]; then
  printf 'Wired connection 1\nlo\n'
  exit 0
fi
if [ "${VIA_SUDO:-0}" = 1 ]; then
  printf 'sudo-nmcli %s\n' "$*" >>"$NM_LOG"
  exit 0
fi
if [ "${NM_ERR:-auth}" = auth ]; then
  echo "Error: Failed to modify connection 'Wired connection 1': Insufficient privileges" >&2
  exit 10
fi
echo "Error: unknown connection 'bad'" >&2
exit 10
STUB
  cat >"$T/bin/sudo" <<'STUB'
#!/bin/sh
printf 'sudo-called\n' >>"$NM_LOG"
VIA_SUDO=1 exec "$@"
STUB
  chmod +x "$T/bin/nmcli" "$T/bin/sudo"
  : >"$T/nm.log"
}
network_dns() { NM_LOG="$T/nm.log" PATH="$T/bin:$PATH" bash "$ROOT/security/scripts/network-dns-setup.sh" "$@" 2>&1; }

@test "ensure_rust_toolchain sets a default on a fresh rustup" {
  setup_rust
  PATH="$T/bin:$PATH" ensure_rust_toolchain >/dev/null
  grep -qx 'rustup default stable' "$T/rustup.log"
}

@test "ensure_rust_toolchain leaves a working toolchain alone" {
  setup_rust
  : >"$T/default-set"
  PATH="$T/bin:$PATH" ensure_rust_toolchain >/dev/null
  [[ ! -s $T/rustup.log ]]
}

@test "ensure_rust_toolchain fails without cargo and rustup" {
  setup_rust
  PATH="$T/none" run ensure_rust_toolchain
  [[ $status -ne 0 ]]
}

@test "paru and ghidra-cli builds use the shared Rust toolchain helper" {
  before ensure_rust_toolchain 'makepkg -si' "$ROOT/provision/scripts/bootstrap-aur.sh"
  grep -q ensure_rust_toolchain "$ROOT/ai/scripts/install-ghidra-cli.sh"
  run grep -q 'rustup default stable' "$ROOT/ai/scripts/install-ghidra-cli.sh"
  [[ $status -eq 1 ]]
}

@test "configure.sh runs after what its modules need, before privacy and check" {
  local dep
  for dep in 'stow -d stow -R -t "$HOME"' 'fnm install 22' 'run_step "Coding agents"' 'run_step "GNOME extensions"'; do
    before "$dep" 'CONFIGURE_ONCE=1 bash provision/scripts/configure.sh'
  done
  before 'CONFIGURE_ONCE=1 bash provision/scripts/configure.sh' 'bash security/scripts/privacy-hardener.sh'
}

@test "install.sh and stow-only.sh reject root" {
  grep -qE 'EUID.*-eq 0' "$I"
  grep -qE 'EUID.*-eq 0' "$ROOT/stow-only.sh"
}

@test "install.sh traps INT/TERM (so the sudo keepalive is killed) and quotes STOW_CMD" {
  grep -q "trap 'exit 130' INT" "$I"
  grep -q "trap 'exit 143' TERM" "$I"
  grep -q '"$STOW_CMD" "stow/$dir" "$HOME"' "$I"
}

@test "stow-only.sh runs from the repo root" {
  grep -q 'cd "$(dirname "$0")"' "$ROOT/stow-only.sh"
}

@test "~/.config exists before stow -R" {
  before 'mkdir -p "$HOME/.config"' 'stow -d stow -R -t "$HOME"'
}

@test "the P15 profile rebuilds initramfs only when it changed" {
  grep -q 'INITRAMFS_CHANGED -eq 1' "$ROOT/profiles/thinkpad-p15.sh"
}

@test "AUR install runs after system-setup.sh (makepkg x86-64-v3)" {
  before 'bash system/scripts/system-setup.sh' 'run_step "AUR install"'
}

@test "agent skills sync before Headroom setup" {
  before 'run_step "Agent skills pre-sync"' 'run_step "Headroom setup"'
}

@test "gnome-session-setup.sh never stows with --adopt (it overwrites tracked files)" {
  run grep -qE 'stow[[:space:]].*--adopt' "$ROOT/desktop/scripts/gnome-session-setup.sh"
  [[ $status -eq 1 ]]
}

@test "GNOME extensions: downloaded once, then one enable pass by install.sh" {
  grep -q 'env SKIP_GNOME_EXTENSIONS=1 bash desktop/scripts/gnome-session-setup.sh' "$I"
  grep -q 'SKIP_GNOME_EXTENSIONS:-0} != 1' "$ROOT/desktop/scripts/gnome-session-setup.sh"
  [[ $(grep -cE '(bash|run_step .*) desktop/scripts/(install-dash2dock|fetch-gnome-extensions)\.sh' "$I") -eq 1 ]]
  before 'bash desktop/scripts/fetch-gnome-extensions.sh' 'run_step "GNOME extensions"'
}

@test "user units are reloaded before tmp-semgrep-cleanup.timer is enabled" {
  local f r e
  for f in "$I" "$ROOT/stow-only.sh"; do
    # The same line is fine: `daemon-reload && … enable --now …`.
    r="$(line 'systemctl --user daemon-reload' "$f")"
    e="$(line 'enable --now tmp-semgrep-cleanup.timer' "$f")"
    ((r <= e))
  done
}

@test "install.sh offers SKIP_THEME / SKIP_RICE and runs rice-setup" {
  grep -q '"${SKIP_THEME:-0}" = 1' "$I"
  grep -q '"${SKIP_RICE:-0}" = 1' "$I"
  grep -q desktop/scripts/rice-setup.sh "$I"
}

@test "the headless VM guest skips the theme, has a session bus and keeps OVMF vars" {
  local g="$ROOT/provision/scripts/vm-stageb-guest.sh"
  grep -qx 'export SKIP_THEME=1' "$g"
  grep -q 'dbus-run-session -- bash ./install.sh' "$g"
  # Stage A's OVMF vars hold the boot entry.
  grep -q '\[\[ -f $WORK/OVMF_VARS.fd \]\] || cp' "$ROOT/provision/scripts/vm-stageb-run.sh"
}

@test "HEADLESS_OK accepts only the selftest failures expected on headless QEMU" {
  local hok
  hok="$(sed -n "s/^HEADLESS_OK='\(.*\)'$/\1/p" "$ROOT/provision/scripts/vm-stageb-guest.sh")"
  [[ -n $hok ]]
  grep -qE "$hok" <<<'✗ t14s-selftest: FAIL bluetooth FAIL pipewire '
  run grep -qE "$hok" <<<'✗ t14s-selftest: FAIL bluetooth FAIL firewalld '
  [[ $status -eq 1 ]]
}

@test "network-dns-setup.sh skips bridge/tun/vpn connections (virbr0/docker0 break ipv6.dns)" {
  grep -qE 'bridge *\| *tun *\| *tap *\| *loopback *\| *wireguard *\| *vpn' "$ROOT/security/scripts/network-dns-setup.sh"
}

@test "network-dns-setup.sh retries with sudo on a polkit denial" {
  setup_nmcli
  run network_dns
  echo "$output"
  cat "$T/nm.log"
  [[ $status -eq 0 ]]
  grep -q 'sudo-nmcli connection modify Wired connection 1' "$T/nm.log"
  grep -q 'sudo-nmcli connection up Wired connection 1' "$T/nm.log"
}

@test "network-dns-setup.sh fails on other nmcli errors without sudo" {
  setup_nmcli
  NM_ERR=other run network_dns bad
  echo "$output"
  [[ $status -ne 0 ]]
  [[ ! -s $T/nm.log ]]
}
