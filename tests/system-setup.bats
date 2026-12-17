#!/usr/bin/env bats
# system/scripts/system-setup.sh against a fake root (SYSTEM_ROOT, no sudo):
# stow file symlink, folded dir symlink, identical file, drifted file + backup,
# 700 parent dir, location-owned skip, AMDGPU LIBVA rewrite, retired makepkg
# drop-in, default DMI detection.

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SETUP="$REPO_ROOT/system/scripts/system-setup.sh"
  SRC="$REPO_ROOT/system"
  R="$BATS_TEST_TMPDIR/root"
  mkdir -p "$R"
}

# system_setup [VAR=value…|-u VAR]: run system-setup.sh on $R; must exit 0.
system_setup() {
  run env "$@" SYSTEM_ROOT="$R" bash "$SETUP"
  echo "$output"
  [[ $status -eq 0 ]]
}

# Every pre-existing state system-setup.sh must handle.
seed_root() {
  mkdir -p "$R/etc/systemd/system" "$R/etc/udev/rules.d" "$R/etc/kernel"
  ln -s "$SRC/etc/systemd/system/virbr0-up.service" "$R/etc/systemd/system/virbr0-up.service" # stowed file
  ln -s "$SRC/etc/systemd/sleep.conf.d" "$R/etc/systemd/sleep.conf.d"                         # folded dir
  cp "$SRC/etc/udev/rules.d/61-thinkpad-charge-limit.rules" "$R/etc/udev/rules.d/"            # identical
  echo "# drift" >"$R/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules"                # drifted
  mkdir -m 700 "$R/etc/environment.d"                                                         # hidden parent
  # A foreign cmdline stays untouched (the installer / profile owns it).
  echo "rd.luks.name=keep=cryptroot nvidia_drm.modeset=1" >"$R/etc/kernel/cmdline"
}

@test "stow symlinks (file and folded dir) become real files" {
  seed_root
  system_setup SYSTEM_IS_AMDGPU=0
  [[ -f $R/etc/systemd/system/virbr0-up.service && ! -L $R/etc/systemd/system/virbr0-up.service ]]
  [[ -d $R/etc/systemd/sleep.conf.d && ! -L $R/etc/systemd/sleep.conf.d ]]
  cmp -s "$SRC/etc/systemd/sleep.conf.d/s2idle.conf" "$R/etc/systemd/sleep.conf.d/s2idle.conf"
}

@test "identical files are left alone, drifted files replaced and backed up" {
  seed_root
  system_setup SYSTEM_IS_AMDGPU=0
  [[ $output != *'Installed /etc/udev/rules.d/61-thinkpad-charge-limit.rules'* ]]
  cmp -s "$SRC/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules" \
    "$R/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules"
  grep -qx "# drift" "$R"/var/backups/dotfiles-system/*/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules
}

@test "a 700 parent dir is made traversable, installed files are 644" {
  seed_root
  system_setup SYSTEM_IS_AMDGPU=0
  [[ $(stat -c %a "$R/etc/environment.d") == 755 ]]
  [[ $(stat -c %a "$R/etc/environment.d/99-wayland.conf") == 644 ]]
}

@test "perf sysctl is installed (linux-hardened defaults paranoid to 3)" {
  system_setup SYSTEM_IS_AMDGPU=0
  [[ $(stat -c %a "$R/etc/sysctl.d/99-perf.conf") == 644 ]]
  grep -qx "kernel.perf_event_paranoid = 2" "$R/etc/sysctl.d/99-perf.conf"
}

@test "the curl AppArmor override lets foxcage image builds write extension XPIs" {
  system_setup SYSTEM_IS_AMDGPU=0
  [[ $(stat -c %a "$R/etc/apparmor.d/local/curl") == 644 ]]
  grep -qx '/opt/foxcage-extensions/\*.xpi w,' "$R/etc/apparmor.d/local/curl"
}

@test "files owned elsewhere are not installed (cmdline, geolocation)" {
  seed_root
  system_setup SYSTEM_IS_AMDGPU=0
  grep -qx "rd.luks.name=keep=cryptroot nvidia_drm.modeset=1" "$R/etc/kernel/cmdline"
  [[ ! -e $R/etc/geolocation ]]
}

@test "the private home location (geolocation.local) is never installed" {
  # It is gitignored, so run a copy of the repo parts the script uses with one.
  local repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/provision"
  cp -a "$REPO_ROOT/system" "$repo/"
  cp -a "$REPO_ROOT/provision/lib" "$repo/provision/"
  printf '# private\n1.0\n2.0\n' >"$repo/system/etc/geolocation.local"
  SETUP="$repo/system/scripts/system-setup.sh"
  system_setup SYSTEM_IS_AMDGPU=0
  [[ ! -e $R/etc/geolocation.local ]]
}

@test "a second run is a no-op" {
  seed_root
  system_setup SYSTEM_IS_AMDGPU=0
  system_setup SYSTEM_IS_AMDGPU=0
  [[ $output == *'System files already match'* ]]
}

@test "the lid logind drop-in is always installed" {
  system_setup SYSTEM_IS_AMDGPU=0
  cmp -s "$SRC/etc/systemd/logind.conf.d/thinkpad-lid.conf" "$R/etc/systemd/logind.conf.d/thinkpad-lid.conf"
}

@test "Intel (default): 99-wayland.conf keeps LIBVA_DRIVER_NAME=iHD" {
  system_setup SYSTEM_IS_AMDGPU=0
  grep -qx LIBVA_DRIVER_NAME=iHD "$R/etc/environment.d/99-wayland.conf"
}

@test "AMD GPU: radeonsi LIBVA driver and the ThinkPad udev rules" {
  system_setup SYSTEM_IS_AMDGPU=1
  grep -qx LIBVA_DRIVER_NAME=radeonsi "$R/etc/environment.d/99-wayland.conf"
  cmp -s "$SRC/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules" \
    "$R/etc/udev/rules.d/71-thinkpad-t14s-touchpad-wakeup.rules"
  cmp -s "$SRC/etc/udev/rules.d/61-thinkpad-charge-limit.rules" "$R/etc/udev/rules.d/61-thinkpad-charge-limit.rules"
}

@test "the retired makepkg drop-in 99-x86-64-v3.conf is replaced by zz-x86-64-v3.conf" {
  mkdir -p "$R/etc/makepkg.conf.d"
  cp "$SRC/etc/makepkg.conf.d/zz-x86-64-v3.conf" "$R/etc/makepkg.conf.d/99-x86-64-v3.conf"
  system_setup
  [[ ! -e $R/etc/makepkg.conf.d/99-x86-64-v3.conf ]]
  cmp -s "$SRC/etc/makepkg.conf.d/zz-x86-64-v3.conf" "$R/etc/makepkg.conf.d/zz-x86-64-v3.conf"
}

@test "a foreign file at the retired makepkg path is kept" {
  mkdir -p "$R/etc/makepkg.conf.d"
  printf 'CFLAGS+=" -march=x86-64-v3" # my own\n' >"$R/etc/makepkg.conf.d/99-x86-64-v3.conf"
  system_setup
  [[ -f $R/etc/makepkg.conf.d/99-x86-64-v3.conf ]]
}

@test "a dangling stow symlink at the retired makepkg path is removed" {
  mkdir -p "$R/etc/makepkg.conf.d"
  ln -s "$BATS_TEST_TMPDIR/gone/99-x86-64-v3.conf" "$R/etc/makepkg.conf.d/99-x86-64-v3.conf"
  system_setup
  [[ ! -L $R/etc/makepkg.conf.d/99-x86-64-v3.conf ]]
}

@test "the x86-64-v3 drop-in wins over pacman's rust.conf" {
  # makepkg sources conf.d in glob order; rust.conf sets RUSTFLAGS outright.
  local d="$BATS_TEST_TMPDIR/mkconf.d"
  mkdir -p "$d"
  printf 'RUSTFLAGS="-C force-frame-pointers=yes"\n' >"$d/rust.conf"
  cp "$SRC/etc/makepkg.conf.d/zz-x86-64-v3.conf" "$d/"
  run bash -c 'for f in "$1"/*.conf; do source "$f"; done; printf %s "$RUSTFLAGS"' _ "$d"
  echo "$output"
  [[ $output == '-C force-frame-pointers=yes -C target-cpu=x86-64-v3' ]]
}

@test "the real DMI detection (no override) runs cleanly on any host" {
  system_setup -u SYSTEM_IS_AMDGPU
}
