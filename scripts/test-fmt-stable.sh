#!/usr/bin/env bash
# test-fmt-stable.sh — run the test suites against a copy of the repo with every
# shell script shfmt-formatted. scripts/fmt.sh converts files as they are touched,
# so a test that pattern-matches source layout (column-0 anchors, `cat > f`,
# `(( x ))`) would break on an unrelated edit; this catches it up front.
#
# Sandboxed (bubblewrap: read-only host, private /tmp, no network): a broken
# extraction in a test can run installer code, and that must never reach the host.
# Without bwrap this refuses to run rather than run unsandboxed.
# tests/tui-pty.test.sh is skipped: it drives real TUIs in a PTY and never
# matches source text, so formatting cannot affect it (saves ~12s).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

if ! command -v bwrap >/dev/null 2>&1; then
  echo "test-fmt-stable.sh: bubblewrap (bwrap) is required to sandbox the run (pacman -S bubblewrap)" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

# The working tree as it is: skip tracked files deleted but not yet committed.
git ls-files -z -co --exclude-standard \
  | while IFS= read -r -d '' f; do
    if [[ -e $f || -L $f ]]; then printf '%s\0' "$f"; fi
  done \
  | xargs -0 cp -a --parents -t "$work"
cd "$work"
# Only the snapshot is isolated from the user's git config and hooks
# (core.hooksPath); the tests run with the same environment as `make test`.
snap() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git "$@"; }
snap init -q
snap add -A
snap -c user.name=fmt -c user.email=fmt@localhost commit -qm "chore: snapshot"
bash scripts/fmt.sh --all

# /dev is the host's: Stage A dry-run tests read the real disk layout (read-only
# for an unprivileged user; nothing here runs as root). No network: the live
# Kali URL probe (on under CI=true) is off here; the plain test run covers it.
bwrap --ro-bind / / --dev-bind /dev /dev --proc /proc --tmpfs /tmp \
  --bind "$work" "$work" --chdir "$work" \
  --unshare-net --unshare-ipc --unshare-pid --die-with-parent \
  --setenv KALI_TEST_NET 0 \
  bash -c '
    failed=()
    for t in tests/*.test.sh; do
      [[ $t == tests/tui-pty.test.sh ]] && continue
      bash "$t" >/dev/null 2>&1 || failed+=("$t")
    done
    if ! command -v bats >/dev/null 2>&1; then
      failed+=("tests/*.bats (bats not installed)")
    elif ! bats tests/ >/tmp/bats.log 2>&1; then
      failed+=("tests/*.bats")
      grep -A6 "^not ok" /tmp/bats.log >&2
    fi
    for t in tests/host-check.test.sh tests/smoke.test.sh; do
      (cd stage-a && bash "$t") >/dev/null 2>&1 || failed+=("stage-a/$t")
    done
    if ((${#failed[@]})); then
      printf "FAIL: tests depend on shell formatting (rerun each in a formatted copy to see why): %s\n" "${failed[*]}" >&2
      exit 1
    fi
  '
echo "PASS: tests pass with every shell script formatted"
