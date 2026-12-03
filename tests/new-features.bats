#!/usr/bin/env bats
# Modular package bundles, secrets-bootstrap, post-update --full, git-setup
# local.env, Makefile targets, vm-stageb-run.sh overlay wiring, doc links.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
}

# Package bundles: a repo with a small pacman.txt / aur.txt; pacman knows nothing.
setup_lists() {
  mkdir -p "$T/repo/packages" "$T/repo/provision/lib" "$T/bin"
  cp "$ROOT/provision/lib/pkg-lists.sh" "$ROOT/provision/lib/no-ai.sh" "$ROOT/provision/lib/dmi.sh" "$T/repo/provision/lib/"
  printf '%s\n' git ghidra jdk-openjdk jdk17-openjdk openssl-3 >"$T/repo/packages/pacman.txt"
  printf '%s\n' forgit vscodium-bin cursor-bin antigravity-ide flutter-bin >"$T/repo/packages/aur.txt"
  printf '#!/bin/sh\nexit 1\n' >"$T/bin/pacman"
  chmod +x "$T/bin/pacman"
}
# targets pacman|aur [VAR=value…]: the bundle's package list.
targets() {
  local kind=$1
  shift
  # NO_AI=0: the host's --no-ai choice (env or marker) must not change the lists.
  env NO_AI=0 REPO_ROOT="$T/repo" DMI_SYSFS_ROOT="$T/none" PCI_SYSFS_ROOT="$T/none" PATH="$T/bin:$PATH" "$@" \
    bash -c 'source "$REPO_ROOT/provision/lib/pkg-lists.sh"; '"${kind}_targets"
}

# secrets ARGS…: secrets-bootstrap.sh on $T/secrets with the OpenSSL backend.
secrets() {
  DOTFILES_SECRETS_DIR="${SDIR:-$T/secrets}" DOTFILES_FORCE_OPENSSL=1 DOTFILES_SECRETS_PASS=unit-test-pass \
    bash "$ROOT/security/scripts/secrets-bootstrap.sh" "$@"
}
need_openssl() { command -v openssl >/dev/null || skip "openssl not installed"; }

@test "default bundles include RE tools, IDEs and flutter" {
  setup_lists
  targets pacman | grep -qx ghidra
  run targets aur
  [[ $'\n'$output$'\n' == *$'\ncursor-bin\n'* && $'\n'$output$'\n' == *$'\nflutter-bin\n'* ]]
}

@test "MINIMAL_PACKAGES=1 keeps the base and drops RE/JDK packages and AUR extras" {
  setup_lists
  run targets pacman MINIMAL_PACKAGES=1
  echo "$output"
  grep -qx git <<<"$output"
  run grep -xE 'ghidra|jdk-openjdk|jdk17-openjdk|openssl-3' <<<"$output"
  [[ $status -eq 1 ]]
  [[ $(targets aur MINIMAL_PACKAGES=1) == forgit ]]
}

@test "SKIP_MOBILE_DEV=1 drops only flutter-bin" {
  setup_lists
  run targets aur SKIP_MOBILE_DEV=1
  echo "$output"
  grep -qx cursor-bin <<<"$output"
  run grep -qx flutter-bin <<<"$output"
  [[ $status -eq 1 ]]
}

@test "secrets: init, lock and unlock round-trip with mode 600" {
  need_openssl
  secrets init >/dev/null
  [[ -f $T/secrets/local.env && -f $T/secrets/local.env.enc ]]
  [[ $(stat -c %a "$T/secrets/local.env") == 600 ]]
  printf 'GIT_USER_NAME="Test User"\nGIT_USER_EMAIL="test@example.com"\n' >"$T/secrets/local.env"
  secrets lock >/dev/null
  rm "$T/secrets/local.env"
  secrets unlock >/dev/null
  grep -qx 'GIT_USER_NAME="Test User"' "$T/secrets/local.env"
  [[ $(stat -c %a "$T/secrets/local.env") == 600 ]]
}

@test "secrets status passes on a 0600 file and fails on 0644" {
  need_openssl
  secrets init >/dev/null
  secrets status >/dev/null
  chmod 644 "$T/secrets/local.env"
  run secrets status
  [[ $status -eq 1 ]]
}

@test "secrets --help does not print the script's set line" {
  run bash "$ROOT/security/scripts/secrets-bootstrap.sh" --help
  [[ $output != *'set -euo'* ]]
}

@test "secrets unlock without an archive fails and leaves no temp files" {
  need_openssl
  mkdir -p "$T/empty-sec"
  SDIR="$T/empty-sec" run secrets unlock
  [[ $status -eq 1 ]]
  [[ -z $(ls -A "$T/empty-sec") ]]
}

@test "post-update.sh documents --full and rejects unknown flags" {
  bash "$ROOT/provision/scripts/post-update.sh" --help | grep -q -- --full
  run bash "$ROOT/provision/scripts/post-update.sh" --bogus
  [[ $status -eq 2 ]]
}

@test "post-update.sh --full updates packages, agents, skills and runs check --post" {
  local pu="$T/pu" stub expect
  mkdir -p "$pu/repo/scripts" "$pu/repo/provision/scripts" "$pu/repo/ai/scripts" "$pu/bin"
  cp "$ROOT/provision/scripts/post-update.sh" "$pu/repo/provision/scripts/"
  for stub in paru flatpak fc-cache nvim tldr agentsync; do
    printf '#!/bin/sh\necho "%s $*" >>"%s/pu.log"\n' "$stub" "$pu" >"$pu/bin/$stub"
  done
  printf '#!/bin/sh\necho "check $*" >>"%s/pu.log"\n' "$pu" >"$pu/repo/scripts/check.sh"
  printf '#!/bin/sh\necho "skills $*" >>"%s/pu.log"\n' "$pu" >"$pu/repo/ai/scripts/sync-agent-skills.sh"
  printf '#!/bin/sh\necho "flatpaks $*" >>"%s/pu.log"\n' "$pu" >"$pu/repo/provision/scripts/install-flatpaks.sh"
  chmod +x "$pu/bin/"* "$pu/repo/scripts/"*.sh "$pu/repo/provision/scripts/"*.sh "$pu/repo/ai/scripts/"*.sh
  run env PATH="$pu/bin:/usr/bin:/bin" SKIP_OPS_HYGIENE=1 bash "$pu/repo/provision/scripts/post-update.sh" --full
  echo "$output"
  cat "$pu/pu.log"
  [[ $status -eq 0 ]]
  for expect in 'paru -Syu' 'flatpaks ' 'agentsync ' 'skills ' 'check --post'; do
    grep -qF "$expect" "$pu/pu.log"
  done
}

@test "git-setup.sh sources local.env only when it is 0600" {
  local blk
  grep -q 'LOCAL_ENV=.*local\.env' "$ROOT/desktop/scripts/git-setup.sh"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  blk="$(extract_range "$ROOT/desktop/scripts/git-setup.sh" '^# Optional local overrides' '^# No TTY')"
  mkdir -p "$T/sec"
  printf 'GIT_USER_NAME="FromLocalEnv"\n' >"$T/sec/local.env"
  chmod 600 "$T/sec/local.env"
  [[ $(DOTFILES_SECRETS_DIR="$T/sec" bash -c "$blk"$'\nprintf %s "${GIT_USER_NAME:-}"') == FromLocalEnv ]]
  chmod 644 "$T/sec/local.env"
  [[ -z $(DOTFILES_SECRETS_DIR="$T/sec" bash -c "$blk"$'\nprintf %s "${GIT_USER_NAME:-}"' 2>/dev/null) ]]
}

@test "Makefile defines ci, drift and fix" {
  grep -q '^ci:' "$ROOT/Makefile"
  grep -q '^drift:' "$ROOT/Makefile"
  grep -q '^fix:' "$ROOT/Makefile"
}

@test "vm-stageb-run.sh defaults to an overlay on the snapshot with its own OVMF_VARS" {
  local vm="$ROOT/provision/scripts/vm-stageb-run.sh"
  grep -q 'OVERLAY=\${OVERLAY:-1}' "$vm"
  grep -q 'qemu-img create -q -f qcow2 -F qcow2 -b' "$vm"
  grep -q 'stageb-OVMF_VARS.fd' "$vm"
}

@test "install.sh exposes --minimal and skips ghidra-cli without RE tools" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  run stageb_source "$ROOT"
  [[ $output == *--minimal* ]]
  [[ $output == *'Skipping ghidra-cli (MINIMAL_PACKAGES/SKIP_RE_TOOLS)'* ]]
}

@test "relative markdown links in tracked docs resolve" {
  run python3 - "$ROOT" <<'PY'
import re, sys
from pathlib import Path
root = Path(sys.argv[1])
link_re = re.compile(r'\[[^\]]*\]\(([^)#\s]+)')
broken = []
for f in sorted(root.rglob('*.md')):
    if any(p in f.parts for p in ('.git', 'stow', 'node_modules')):
        continue
    for i, line in enumerate(f.read_text(encoding='utf-8', errors='replace').splitlines(), 1):
        for m in link_re.finditer(line):
            href = m.group(1)
            if href.startswith(('http://', 'https://', 'mailto:', 'file://')):
                continue
            if not (f.parent / href).resolve().exists():
                broken.append(f"{f.relative_to(root)}:{i}: {href}")
print("\n".join(broken))
sys.exit(1 if broken else 0)
PY
  echo "$output"
  [[ $status -eq 0 ]]
}
