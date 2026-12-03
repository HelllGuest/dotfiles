#!/usr/bin/env bats
# check.sh modes: --stage-a runs the installer's host-check.sh (strict on the
# T14s Gen 3 AMD, informational elsewhere), --drift / --fix, bad args exit 2,
# and the default mode runs the Stage A follow-ups and stays what install.sh calls.

# Isolated copy per test: no sibling ~/t14s-arch-install, fake DMI, sudo without a cached ticket.
setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  CHECK="$T/repo/scripts/check.sh"
  mkdir -p "$T/repo/scripts" "$T/repo/provision/lib" "$T/home" "$T/bin" "$T/inst/tests" "$T/dmi"
  cp "$ROOT/scripts/check.sh" "$ROOT/scripts/drift.sh" "$T/repo/scripts/"
  cp -r "$ROOT/scripts/check.d" "$T/repo/scripts/"
  cp "$ROOT/provision/lib/dmi.sh" "$ROOT/provision/lib/pkg-lists.sh" "$ROOT/provision/lib/no-ai.sh" "$T/repo/provision/lib/"
  sudo_cached 0
}

# sudo_cached 1|0: the stub sudo has (1) or lacks (0) a cached ticket.
sudo_cached() { printf '#!/bin/sh\nexit %s\n' "$((1 - $1))" >"$T/bin/sudo" && chmod +x "$T/bin/sudo"; }
# -u NO_AI: the host's --no-ai choice must not reach check.sh (the marker is
# under the fake HOME).
check() { env -u NO_AI HOME="$T/home" PATH="$T/bin:$PATH" DMI_SYSFS_ROOT="$T/dmi" "$@" 2>&1; }

# Stage A: a host-check.sh that exits RC, and the DMI product name.
host_check_exits() { printf '#!/bin/bash\necho "HOSTCHECK ran"\nexit %s\n' "$1" >"$T/inst/tests/host-check.sh"; }
dmi() {
  printf '%s\n' "$1" >"$T/dmi/product_name"
  touch "$T/dmi/product_family" "$T/dmi/product_version" "$T/dmi/product_sku"
}
stage_a() { check "$@" bash "$CHECK" --stage-a; }

# Drift: one tracked and one untracked package per source.
setup_drift() {
  mkdir -p "$T/repo/packages" "$T/repo/stow/demo"
  printf '%s\n' pkg-a >"$T/repo/packages/pacman.txt"
  printf '%s\n' aur-a >"$T/repo/packages/aur.txt"
  printf '%s\n' org.ok.App >"$T/repo/packages/flatpak.txt"
  cat >"$T/bin/pacman" <<'EOF'
#!/bin/sh
case "$1" in
  -Qqen) printf '%s\n' pkg-a pkg-extra ;;
  -Qqem) printf '%s\n' aur-a aur-extra ;;
esac
EOF
  printf '#!/bin/sh\n[ "$1" = list ] && printf "%%s\\n" org.ok.App org.extra.App\n' >"$T/bin/flatpak"
  chmod +x "$T/bin/pacman" "$T/bin/flatpak"
}

# Fix: stub fixers log to $T/fix.log; the post checks are one stub.
setup_fix() {
  mkdir -p "$T/repo/security/scripts"
  printf '#!/bin/sh\necho FIX_BROWSER_RAN >>"%s/fix.log"\n' "$T" >"$T/repo/security/scripts/browser-hardening.sh"
  printf '#!/bin/sh\necho FIX_AGENTSYNC_RAN >>"%s/fix.log"\n' "$T" >"$T/bin/agentsync"
  chmod +x "$T/repo/security/scripts/browser-hardening.sh" "$T/bin/agentsync"
  rm -f "$T/repo/scripts/check.d/"*.sh
  printf 'echo POST_CHECK_RAN\n' >"$T/repo/scripts/check.d/10-stub.sh"
}

@test "bad arguments exit 2" {
  run bash "$CHECK" --bogus
  [[ $status -eq 2 ]]
  run bash "$CHECK" --post --extra
  [[ $status -eq 2 ]]
}

@test "--help documents --stage-a, --drift and --fix" {
  run bash "$CHECK" --help
  [[ $output == *--stage-a* && $output == *--drift* && $output == *--fix* ]]
}

@test "--drift reports untracked packages and still passes" {
  setup_drift
  run check bash "$CHECK" --drift
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *pkg-extra* && $output == *aur-extra* && $output == *org.extra.App* ]]
}

@test "--drift --strict fails on package drift" {
  setup_drift
  run check bash "$CHECK" --drift --strict
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "--drift fails on a broken stow symlink" {
  setup_drift
  ln -s "$T/repo/stow/demo/gone" "$T/home/broken-dot"
  run check bash "$CHECK" --drift
  echo "$output"
  [[ $status -eq 1 && $output == *'broken stow symlink'* ]]
}

@test "--fix without cached sudo: user-layer fixers, then the post checks" {
  setup_fix
  run check T14S_SELFTEST_BIN="$T/none" bash "$CHECK" --fix
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx FIX_AGENTSYNC_RAN "$T/fix.log"
  grep -qx FIX_BROWSER_RAN "$T/fix.log"
  [[ $output == *'user layer only'* && $output == *POST_CHECK_RAN* ]]
}

@test "--fix with cached sudo runs browser-hardening with full /etc access" {
  setup_fix
  sudo_cached 1
  run check T14S_SELFTEST_BIN="$T/none" bash "$CHECK" --fix
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx FIX_BROWSER_RAN "$T/fix.log"
  [[ $output != *'user layer only'* ]]
}

@test "--stage-a on a T14s with a passing host-check passes and hints the root pass" {
  dmi 21CRS1PU00
  host_check_exits 0
  run stage_a T14S_INSTALLER_DIR="$T/inst"
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *'HOSTCHECK ran'* && $output == *'✓ Stage A host-check passed'* ]]
  [[ $output == *'root-only Stage A checks skipped'* ]]
}

@test "--stage-a on a T14s fails when host-check fails" {
  dmi 21CRS1PU00
  host_check_exits 1
  run stage_a T14S_INSTALLER_DIR="$T/inst"
  echo "$output"
  [[ $status -eq 1 && $output == *'✗ Stage A host-check reported FAIL'* ]]
}

@test "--stage-a elsewhere reports a failing host-check as informational" {
  dmi 20SUS0R700
  host_check_exits 1
  run stage_a T14S_INSTALLER_DIR="$T/inst"
  echo "$output"
  [[ $status -eq 0 && $output == *informational* ]]
}

@test "--stage-a without an installer dir fails with a STAGE_A_DIR hint" {
  dmi 21CRS1PU00
  run stage_a T14S_INSTALLER_DIR="$T/nowhere"
  echo "$output"
  [[ $status -eq 1 && $output == *'stage-a not found'* && $output == *STAGE_A_DIR* ]]
  run stage_a STAGE_A_DIR="$T/nowhere"
  [[ $status -eq 1 && $output == *'stage-a not found'* ]]
}

@test "--stage-a honors STAGE_A_DIR" {
  dmi 21CRS1PU00
  host_check_exits 0
  run stage_a STAGE_A_DIR="$T/inst"
  echo "$output"
  [[ $status -eq 0 && $output == *'HOSTCHECK ran'* && $output == *'✓ Stage A host-check passed'* ]]
}

@test "--stage-a finds the in-repo stage-a/ by default" {
  dmi 21CRS1PU00
  mkdir -p "$T/repo/stage-a/tests"
  printf '#!/bin/bash\necho "INREPO HOSTCHECK ran"\nexit 0\n' >"$T/repo/stage-a/tests/host-check.sh"
  run stage_a
  echo "$output"
  [[ $status -eq 0 && $output == *'INREPO HOSTCHECK ran'* && $output == *'✓ Stage A host-check passed'* ]]
}

@test "default mode: install.sh calls it, it runs the Stage A follow-ups and the theme check" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q 'bash scripts/check.sh \\' <(stageb_source "$ROOT")
  grep -qx stage_a_followups "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh
  # Stock Adwaita, verified via theme-setup.sh --check.
  grep -q 'theme-setup.sh" --check' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh
}
