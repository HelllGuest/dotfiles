#!/usr/bin/env bats
# install-foxcage.sh: pins wired, SHA-256 enforced, layout + --install, no network.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/provision/scripts/install-foxcage.sh"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
}

# Fixtures and a stub curl that serves them by basename and records the URLs
# (no network). The fake foxcage records its --install call and the path it
# ran from; FOXCAGE_FAIL=1 makes --install fail like a real error would.
setup_fixtures() {
  mkdir -p "$T/fixture" "$T/stub"
  printf '#!/bin/sh\necho "$0 $*" >>"$HOME/install.log"\n[ "${FOXCAGE_FAIL:-0}" = 1 ] && exit 3\nexit 0\n' \
    >"$T/fixture/foxcage"
  printf 'png' >"$T/fixture/foxcage.png"
  cat >"$T/stub/curl" <<EOF
#!/usr/bin/env bash
out=; url=
while ((\$#)); do case \$1 in -o) out=\$2; shift 2 ;; -*) shift ;; *) url=\$1; shift ;; esac; done
echo "\$url" >>"$T/urls"
cp "$T/fixture/\${url##*/}" "\$out"
EOF
  chmod +x "$T/stub/curl"
}
sha() { sha256sum "$1" | awk '{print $1}'; }
# run_installer [ENV=VALUE…]: run the installer with digests matching the fixtures.
run_installer() {
  env -i PATH="$T/stub:$PATH" HOME="$H" \
    FOXCAGE_SHA256="$(sha "$T/fixture/foxcage")" \
    FOXCAGE_ICON_SHA256="$(sha "$T/fixture/foxcage.png")" "$@" \
    bash "$SCRIPT" 2>&1
}
# in_check PATTERN: check.sh or one of its check.d parts contains PATTERN.
in_check() { grep -q -- "$1" "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh; }

@test "installer is executable and parses" {
  [[ -x $SCRIPT ]]
  bash -n "$SCRIPT"
}

@test "commit, script and icon pins are wired" {
  # Bumped together with the script on update.
  grep -q 'FOXCAGE_REF:-349056e5afd0172330d93ea55413dcdd8c763fd0' "$SCRIPT"
  grep -q 'f9a87fc60e3c3b3b740ec0dcf64ac1c72287d65cc63269822dd805fb98d0a8fe' "$SCRIPT"
  grep -q '0df41fe24a1ebc1de3bc0a0714b24bfb19f75a49b05ebb719cd96ff9f4f3bf5d' "$SCRIPT"
}

@test "rootless podman dependencies are installed" {
  grep -qx xdg-dbus-proxy "$ROOT/packages/pacman.txt"
  grep -qx passt "$ROOT/packages/pacman.txt"
  # linux-hardened lacks unprivileged overlayfs; without FUSE, rootless storage fails.
  grep -qx fuse-overlayfs "$ROOT/packages/pacman.txt"
  grep -q 'missing+=(fuse-overlayfs)' "$SCRIPT"
}

@test "storage.conf sets the overlay mount_program" {
  # buildah's build-context overlay ignores auto-detection (podman build on linux-hardened).
  grep -qx 'mount_program = "/usr/bin/fuse-overlayfs"' "$ROOT/stow/containers/.config/containers/storage.conf"
}

@test "check.sh probes podman storage and reports foxcage" {
  in_check 'podman storage unusable'
  in_check 'command -v foxcage'
}

@test "install.sh runs install-foxcage.sh, honoring SKIP_FOXCAGE and need_cmd podman" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  src="$(stageb_source "$ROOT")"
  [[ $src == *provision/scripts/install-foxcage.sh* ]]
  [[ $src == *'SKIP_FOXCAGE:-0'* ]]
  # A missing podman must be a recorded failure, not a silent skip.
  grep -B3 'bash provision/scripts/install-foxcage.sh' <<<"$src" | grep -q 'need_cmd podman'
}

@test "installs the pinned script and icon and runs --install from the install dir" {
  setup_fixtures
  run run_installer
  echo "$output"
  [[ $status -eq 0 ]]
  [[ -x $H/.local/share/foxcage/foxcage ]]
  # The icon sits next to the script, or foxcage would fetch an unpinned one.
  [[ -f $H/.local/share/foxcage/foxcage.png ]]
  [[ $(readlink "$H/.local/bin/foxcage") == "$H/.local/share/foxcage/foxcage" ]]
  grep -qx "$H/.local/share/foxcage/foxcage --install" "$H/install.log"
  run grep -v 'gitlab.com/grepular/foxcage/-/raw/349056e5afd0172330d93ea55413dcdd8c763fd0/' "$T/urls"
  echo "unpinned URLs: $output"
  [[ $status -eq 1 ]]
}

@test "a digest mismatch aborts" {
  setup_fixtures
  run run_installer FOXCAGE_SHA256=0000
  echo "$output"
  [[ $status -ne 0 ]]
  [[ $output == *'SHA-256 mismatch'* ]]
}

@test "a failing foxcage --install fails the installer" {
  setup_fixtures
  run run_installer FOXCAGE_FAIL=1
  echo "$output"
  [[ $status -ne 0 ]]
  [[ $output != *'done — run: foxcage'* ]]
}

@test "a FOXCAGE_REF that is not a commit SHA aborts" {
  setup_fixtures
  run run_installer FOXCAGE_REF=main
  echo "$output"
  [[ $status -ne 0 ]]
  [[ $output == *'40-char commit SHA'* ]]
}
