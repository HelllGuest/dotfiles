#!/usr/bin/env bats
# bootvine boot screen: official package, stage 2 + shutdown units, no initrd hook.
# The Stage B steps run for real (sourced, as install.sh does) against stub
# pacman/sudo/systemctl in a per-test temp dir.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$T/bin"
  cat >"$T/bin/pacman" <<'STUB'
#!/bin/sh
[ "$1" = -Q ] && [ "$2" = bootvine ] && [ "${BV_INSTALLED:-0}" = 1 ]
STUB
  cat >"$T/bin/sudo" <<'STUB'
#!/bin/sh
exec "$@"
STUB
  cat >"$T/bin/systemctl" <<STUB
#!/bin/sh
echo "\$*" >>"$T/calls"
exit \${BV_SYSTEMCTL_RC:-0}
STUB
  chmod +x "$T"/bin/*
}

# stage STEP: install-steps.sh helpers + one step + the recorded failure count.
stage() {
  bash -c 'source "$1/provision/lib/install-steps.sh"; source "$1/provision/steps/$2"; echo "FAILED=$INSTALL_FAILED"' _ "$ROOT" "$1"
}
bootvine_step() { PATH="$T/bin:$PATH" stage 11-bootvine.sh 2>&1; }

# Upgrade from AUR bootvine-git: both ship /usr/bin/bootvine with no conflicts=
# metadata, so pacman -S bootvine would abort the whole pacman.txt transaction.
setup_packages() {
  mkdir -p "$T/pk/bin" "$T/pk/repo/packages" "$T/pk/repo/provision/lib" \
    "$T/pk/root/usr/lib/modules/$(uname -r)" "$T/pk/empty"
  cp "$ROOT/provision/lib/pkg-lists.sh" "$ROOT/provision/lib/no-ai.sh" "$ROOT/provision/lib/dmi.sh" "$T/pk/repo/provision/lib/"
  printf '%s\n' bash bootvine zsh >"$T/pk/repo/packages/pacman.txt"
  cp "$T/bin/sudo" "$T/pk/bin/sudo"
  cat >"$T/pk/bin/pacman" <<'STUB'
#!/usr/bin/env bash
case $1 in
  -Q) [[ -n ${PK_GIT:-} && $2 == bootvine-git ]]; exit ;;
  -R) echo "$*" >>"$PK_RM"; exit "${PK_RM_RC:-0}" ;;
  -S|-Syu) while [[ $1 != -- ]]; do shift; done; shift; printf '%s\n' "$@" >"$PK_OUT" ;;
esac
STUB
  chmod +x "$T/pk/bin/pacman"
}
# packages_step GIT_INSTALLED RM_RC TAG [MODULES_ROOT]
packages_step() {
  (cd "$T/pk/repo" && PK_GIT=$1 PK_RM_RC=$2 PK_RM="$T/pk/$3.rm" PK_OUT="$T/pk/$3.out" \
    DOTFILES_MODULES_ROOT="${4:-$T/pk/root}" PATH="$T/pk/bin:$PATH" stage 10-packages.sh 2>&1) </dev/null
}

@test "pacman.txt installs the official bootvine package" {
  grep -qx bootvine "$ROOT/packages/pacman.txt"
}

@test "aur.txt does not build bootvine-git" {
  run grep -q bootvine "$ROOT/packages/aur.txt"
  [[ $status -eq 1 ]]
}

@test "no file adds the sd-bootvine initrd hook" {
  # The hook would put bootvine in front of the LUKS prompt. check.sh / check.d
  # only detect it in /etc/mkinitcpio.conf, so they are excluded.
  run grep -rn --exclude-dir=.git --exclude-dir=check.d \
    --exclude-dir=logs --exclude-dir=History --exclude-dir=Cache --exclude-dir='Code Cache' --exclude-dir=GPUCache \
    --exclude=bootvine.bats --exclude=CHANGELOG.md --exclude=README.md --exclude=check.sh \
    -e 'HOOKS=.*sd-bootvine' -e 'install --initrd' "$ROOT"
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "enables both units without starting them" {
  BV_INSTALLED=1 bootvine_step
  # The shutdown unit has its own [Install]; --now would take tty12 mid-session.
  [[ $(cat "$T/calls") == 'enable bootvine.service bootvine-shutdown.service' ]]
}

@test "missing bootvine is a recorded failure, not a silent skip" {
  BV_INSTALLED=0 run bootvine_step
  echo "$output"
  [[ ! -e $T/calls ]]
  [[ $output == *'bootvine not installed'* ]]
  [[ ${lines[-1]} == FAILED=1 ]]
}

@test "enable failure is recorded and does not abort the install" {
  BV_INSTALLED=1 BV_SYSTEMCTL_RC=1 run bootvine_step
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *'bootvine enable failed'* ]]
  [[ ${lines[-1]} == FAILED=1 ]]
}

@test "packages step swaps bootvine-git for bootvine" {
  setup_packages
  run packages_step 1 0 swap
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 ]]
  [[ $(cat "$T/pk/swap.rm") == '-R --noconfirm bootvine-git' ]]
  grep -qx bootvine "$T/pk/swap.out"
}

@test "failed bootvine-git removal skips bootvine but installs the rest" {
  setup_packages
  run packages_step 1 1 rmfail
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *'could not remove bootvine-git'* ]]
  [[ ${lines[-1]} == FAILED=1 ]]
  # Installing bootvine next to bootvine-git would hit conflicting files.
  run grep -qx bootvine "$T/pk/rmfail.out"
  [[ $status -eq 1 ]]
  grep -qx zsh "$T/pk/rmfail.out"
}

@test "fresh host installs bootvine without pacman -R" {
  setup_packages
  run packages_step "" 0 fresh
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 ]]
  [[ ! -e $T/pk/fresh.rm ]]
  grep -qx bootvine "$T/pk/fresh.out"
}

@test "missing kernel modules report a kernel upgrade" {
  setup_packages
  run packages_step "" 0 kern "$T/pk/empty"
  echo "$output"
  [[ $output == *'Kernel upgraded during this run'* ]]
  [[ ${lines[-1]} == FAILED=1 ]]
}
