#!/usr/bin/env bash
# Boot the Stage A qcow2 and run Stage B (configure.sh + install.sh) from this repo.
#
#   bash provision/scripts/vm-stageb-run.sh
#   DISK=~/arch-vmtest/test-disk.qcow2 bash provision/scripts/vm-stageb-run.sh
#   OVERLAY=0 bash provision/scripts/vm-stageb-run.sh   # write directly to DISK instead of a throwaway overlay
#   STAGEB_INSTALL_ARGS="--no-ai" bash provision/scripts/vm-stageb-run.sh   # flags for the guest's install.sh
#   STAGEB_SKIP_CONFIGURE=1 bash provision/scripts/vm-stageb-run.sh          # isolate install.sh from configure.sh
#   STAGEB_WALLPAPER=1 bash provision/scripts/vm-stageb-run.sh   # also run vm-stageb-wallpaper.sh in the guest
#     (fetches gse-gdm-extension from GitHub; DOTFILES_STAGEB_WALLPAPER=ok|FAILED, informational)
#   STAGEB_SCREENSHOT=1 bash provision/scripts/vm-stageb-run.sh   # implies STAGEB_WALLPAPER=1; GDM greeter PNGs
#     (QMP screendump): $WORK/stageb-gdm-before.png at the login prompt, $WORK/stageb-gdm.png after `wallpaper gdm`
#   The guest gets $WORK/stageb-src: the repo's tracked and unignored files (+ .git without
#   objects), never gitignored local files. The guest password is typed with echo off.
#   Parallel runs: distinct WORK=… and SSH_PORT=… (host forward to guest :22).
#
# Credentials match t14s tests/vm-bootstrap.sh defaults unless overridden.
# Do NOT use USERNAME= here — the host shell often exports USERNAME=jon.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
WORK=${WORK:-$HOME/arch-vmtest}
DISK=${DISK:-$WORK/test-disk.qcow2}
OVERLAY=${OVERLAY:-1}
RAM=${RAM:-4096}
SMP=${SMP:-4}
LUKS_PASS=${LUKS_PASS:-vmtest-luks-pass-change-me}
GUEST_PASS=${GUEST_PASS:-vmtest-user-pass-change-me}
GUEST_USER=${GUEST_USER:-t14svm}
# Flags for the guest's ./install.sh (typed into its shell: flag characters only).
STAGEB_INSTALL_ARGS=${STAGEB_INSTALL_ARGS:-}
STAGEB_SCREENSHOT=${STAGEB_SCREENSHOT:-0}
STAGEB_WALLPAPER=${STAGEB_WALLPAPER:-$STAGEB_SCREENSHOT}

say() { printf '\e[1;34m>>\e[0m %s\n' "$*"; }
die() {
  printf '\e[1;31mERR\e[0m %s\n' "$*" >&2
  exit 1
}

[[ -f $DISK ]] || die "missing disk $DISK (run stage-a/tests/vm-run.sh first)"
[[ -f $REPO/install.sh ]] || die "missing $REPO/install.sh"
[[ -x $REPO/provision/scripts/vm-stageb-guest.sh ]] || die "missing vm-stageb-guest.sh"
[[ $STAGEB_INSTALL_ARGS =~ ^[a-z0-9=,\ -]*$ ]] || die "STAGEB_INSTALL_ARGS: only install.sh flags (a-z 0-9 = , - space)"
[[ $STAGEB_SCREENSHOT == [01] && $STAGEB_WALLPAPER == [01] ]] || die "STAGEB_SCREENSHOT / STAGEB_WALLPAPER: 0 or 1"
[[ $STAGEB_SCREENSHOT == 0 || $STAGEB_WALLPAPER == 1 ]] || die "STAGEB_SCREENSHOT=1 needs STAGEB_WALLPAPER=1 (the greeter shot follows it)"
command -v qemu-system-x86_64 >/dev/null || die "need qemu"
command -v rsync >/dev/null || die "need rsync"
[[ $STAGEB_SCREENSHOT != 1 ]] || command -v python3 >/dev/null || die "need python3 for STAGEB_SCREENSHOT=1"
[[ -e /dev/kvm ]] || die "need kvm"

BOOT_DISK="$DISK"
if [[ $OVERLAY == 1 ]]; then
  command -v qemu-img >/dev/null || die "need qemu-img for OVERLAY=1 (or pass OVERLAY=0)"
  BOOT_DISK="$WORK/stageb-overlay.qcow2"
  # The overlay is recreated below: never on top of (or as) its own backing disk.
  [[ $(realpath -m "$DISK") != "$(realpath -m "$BOOT_DISK")" ]] \
    || die "DISK is this WORK's overlay; use another WORK=… (it would be deleted)"
  rm -f "$BOOT_DISK"
  qemu-img create -q -f qcow2 -F qcow2 -b "$(realpath "$DISK")" "$BOOT_DISK"
  say "created qcow2 overlay $BOOT_DISK (backing: $DISK)"
fi

# shellcheck source=../lib/vm-common.sh
source "$REPO/provision/lib/vm-common.sh"
vm_find_ovmf || die "need edk2-ovmf"
ovmf_code="$OVMF_CODE"
ovmf_vars_src="$OVMF_VARS_SRC"
# Keep the vars Stage A (t14s tests/vm-run.sh, same $WORK) wrote: they hold
# the Linux Boot Manager entry. A fresh copy only when there are none.
[[ -f $WORK/OVMF_VARS.fd ]] || cp "$ovmf_vars_src" "$WORK/OVMF_VARS.fd"
BOOT_VARS="$WORK/OVMF_VARS.fd"
if [[ $OVERLAY == 1 ]]; then
  BOOT_VARS="$WORK/stageb-OVMF_VARS.fd"
  cp "$WORK/OVMF_VARS.fd" "$BOOT_VARS"
fi

PIPE="$WORK/stageb-serial"
rm -f "$PIPE.in" "$PIPE.out"
QEMU_LOG="$WORK/stageb-serial.log"
: >"$QEMU_LOG"
mkfifo "$PIPE.in" "$PIPE.out"
exec 3<>"$PIPE.in" 4<>"$PIPE.out"
cat <&4 | tee -a "$QEMU_LOG" >/dev/null &
TEE_PID=$!

cleanup() {
  kill "${QEMU_PID:-}" "${TEE_PID:-}" 2>/dev/null || true
  rm -f "$PIPE.in" "$PIPE.out" "$WORK/stageb-qmp.sock"
}
trap cleanup EXIT

# The guest's source tree: what git would commit (tracked + unignored), not the
# host's gitignored local files (built tools, extensions, local overrides).
SRC_TREE="$WORK/stageb-src"
rm -rf -- "$SRC_TREE"
mkdir -p "$SRC_TREE"
git -C "$REPO" ls-files -z -co --exclude-standard \
  | rsync -a --from0 --files-from=- --ignore-missing-args "$REPO"/ "$SRC_TREE"/
rsync -a --exclude '/objects' "$REPO/.git"/ "$SRC_TREE/.git"/
say "guest source: $SRC_TREE ($(du -sh "$SRC_TREE" | cut -f1), gitignored files left out)"

HOST_PKGCACHE=${HOST_PKGCACHE:-/var/cache/pacman/pkg}
virtfs_extra=()
use_pkgcache=0
if [[ $HOST_PKGCACHE != none && -d $HOST_PKGCACHE && -r $HOST_PKGCACHE ]]; then
  virtfs_extra=(-virtfs "local,path=${HOST_PKGCACHE},mount_tag=pkgcache,security_model=none,readonly=on")
  use_pkgcache=1
  say "host pkgcache: $HOST_PKGCACHE (9p ro)"
fi

qmp_args=()
QMP_SOCK="$WORK/stageb-qmp.sock"
if [[ $STAGEB_SCREENSHOT == 1 ]]; then
  rm -f "$QMP_SOCK"
  qmp_args=(-qmp "unix:$QMP_SOCK,server=on,wait=off")
fi

# screendump FILE: PNG of the guest display (QEMU's default VGA) over QMP.
screendump() {
  python3 - "$QMP_SOCK" "$1" <<'PY' && say "screenshot: $1" || say "screenshot failed: $1"
import json, socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(30)
s.connect(sys.argv[1])
f = s.makefile("rw")
f.readline()  # greeting
for cmd in ({"execute": "qmp_capabilities"},
            {"execute": "screendump", "arguments": {"filename": sys.argv[2], "format": "png"}}):
    f.write(json.dumps(cmd) + "\n")
    f.flush()
    while True:
        r = json.loads(f.readline())
        if "return" in r or "error" in r:
            break
    if "error" in r:
        sys.exit(r["error"].get("desc", "QMP error"))
PY
}

say "booting $BOOT_DISK (9p:$SRC_TREE) as $GUEST_USER"
qemu-system-x86_64 \
  -enable-kvm -cpu host -m "$RAM" -smp "$SMP" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
  -drive if=pflash,format=raw,file="$BOOT_VARS" \
  -drive file="$BOOT_DISK",if=virtio,format=qcow2 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:${SSH_PORT:-2222}-:22 \
  -device virtio-net,netdev=n0 \
  -virtfs local,path="$SRC_TREE",mount_tag=dotfiles,security_model=none,readonly=on \
  "${virtfs_extra[@]}" \
  "${qmp_args[@]}" \
  -display none \
  -serial pipe:"$PIPE" \
  -monitor none \
  -no-reboot \
  >"$WORK/stageb-qemu.out" 2>"$WORK/stageb-qemu.err" &
QEMU_PID=$!

wait_log() {
  # wait_log <seconds> <regex>
  local secs=$1 pat=$2
  for _ in $(seq 1 "$secs"); do
    if grep -a -E "$pat" "$QEMU_LOG" >/dev/null 2>&1; then return 0; fi
    kill -0 "$QEMU_PID" 2>/dev/null || return 2
    sleep 1
  done
  return 1
}

say "waiting for LUKS passphrase prompt"
if wait_log 180 'passphrase for disk|Please unlock disk|cryptsetup'; then
  say "sending LUKS passphrase (once)"
  printf '%s\r' "$LUKS_PASS" >&3
else
  die "no LUKS prompt (disk unlocked already? see $QEMU_LOG)"
fi

say "waiting for login prompt"
# Match end-of-log login line; ignore earlier noise by requiring recent growth
if ! wait_log 180 't14s-vm login:'; then
  die "never reached login prompt"
fi
# Drain a moment so getty is ready
sleep 2
if [[ $STAGEB_SCREENSHOT == 1 ]]; then
  sleep 20 # the greeter starts after getty
  screendump "$WORK/stageb-gdm-before.png"
fi

say "logging in as $GUEST_USER"
{
  printf '%s\r' "$GUEST_USER"
  sleep 2
  printf '%s\r' "$GUEST_PASS"
  sleep 5
  printf 'bash --norc --noprofile\r'
  sleep 2
  # read -s: the password is not echoed into the serial log.
  printf 'IFS= read -rs DOTFILES_USER_PASS\r'
  sleep 1
  printf '%s\r' "$GUEST_PASS"
  sleep 1
  printf 'export DOTFILES_USER_PASS\r'
  sleep 1
  printf 'export DOTFILES_SRC=/mnt/dotfiles\r'
  sleep 1
  printf 'export STAGEB_VM_PKGCACHE=%s\r' "$use_pkgcache"
  sleep 1
  printf 'export STAGEB_INSTALL_ARGS=%q\r' "$STAGEB_INSTALL_ARGS"
  printf 'export STAGEB_SKIP_CONFIGURE=%q\r' "${STAGEB_SKIP_CONFIGURE:-0}"
  sleep 1
  printf 'export STAGEB_SCREENSHOT=%q\r' "$STAGEB_SCREENSHOT"
  sleep 1
  printf 'export STAGEB_WALLPAPER=%q\r' "$STAGEB_WALLPAPER"
  sleep 1
  printf 'printf %%s\\\\n "$DOTFILES_USER_PASS" | sudo -S mkdir -p /mnt/dotfiles\r'
  sleep 2
  printf 'printf %%s\\\\n "$DOTFILES_USER_PASS" | sudo -S mount -t 9p -o trans=virtio,version=9p2000.L,ro dotfiles /mnt/dotfiles\r'
  sleep 3
  printf 'bash /mnt/dotfiles/provision/scripts/vm-stageb-guest.sh; echo DOTFILES_STAGEB_DONE=$?\r'
} >&3

# Pacman over nested virt is slow; allow 150 min.
say "waiting for Stage B (up to 150 min)"
deadline=$((SECONDS + 9000))
result=""
shot=0
while ((SECONDS < deadline)); do
  # The guest waits 90 s after this marker with the restarted greeter up.
  if [[ $STAGEB_SCREENSHOT == 1 ]] && ((! shot)) && grep -a -q 'DOTFILES_STAGEB_GDM_READY' "$QEMU_LOG"; then
    shot=1
    sleep 30
    screendump "$WORK/stageb-gdm.png"
  fi
  # PASS_HEADLESS before PASS (PASS is a prefix). Allow trailing CR from serial.
  if grep -a -q 'DOTFILES_STAGEB_RESULT=PASS_HEADLESS' "$QEMU_LOG"; then
    result=PASS_HEADLESS
    break
  fi
  if grep -a -qE 'DOTFILES_STAGEB_RESULT=PASS([^_]|$)' "$QEMU_LOG"; then
    result=PASS
    break
  fi
  if grep -a -q 'DOTFILES_STAGEB_RESULT=FAIL' "$QEMU_LOG"; then
    result=FAIL
    break
  fi
  if grep -a -q 'DOTFILES_STAGEB_DONE=0' "$QEMU_LOG"; then
    result=PASS
    break
  fi
  if grep -a -qE 'DOTFILES_STAGEB_DONE=[1-9]' "$QEMU_LOG"; then
    result=FAIL
    break
  fi
  kill -0 "$QEMU_PID" 2>/dev/null || {
    result=DEAD
    break
  }
  sleep 15
done

if kill -0 "$QEMU_PID" 2>/dev/null; then
  printf 'sudo poweroff\r' >&3 || true
  sleep 2
  printf '%s\r' "$GUEST_PASS" >&3 || true
  for _ in $(seq 1 30); do
    kill -0 "$QEMU_PID" 2>/dev/null || break
    sleep 2
  done
  kill "$QEMU_PID" 2>/dev/null || true
fi
wait "$QEMU_PID" 2>/dev/null || true
QEMU_PID=

if [[ $result == PASS || $result == PASS_HEADLESS ]]; then
  say "$result: Stage B on VM"
  grep -a -E 'DOTFILES_STAGEB_|configure\.sh|firewalld|default.zone|install\.sh exit|✓ configure|Finished' "$QEMU_LOG" | tail -50
  exit 0
fi
say "FAIL: result=${result:-TIMEOUT}"
tail -c 40000 "$QEMU_LOG" | tr -cd '\11\12\15\40-\176' | tail -n 120
exit 1
