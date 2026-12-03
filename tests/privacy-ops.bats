#!/usr/bin/env bats
# Privacy / ops hygiene packages + setup scripts.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SEC="$ROOT/security/scripts"
  T="$BATS_TEST_TMPDIR"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
}

# fn FILE NAME: the body of top-level function NAME (fail-closed slice).
fn() { extract_range "$1" "^$2\\(\\) \\{" '^}$'; }

# wheel_group CONF: run usbguard-setup.sh's ensure_ipc_wheel_group on CONF.
wheel_group() {
  local body
  body="$(fn "$SEC/usbguard-setup.sh" ensure_ipc_wheel_group)"
  bash -euo pipefail -c "$body"$'\n''ensure_ipc_wheel_group "$1"' _ "$1"
}

# global_dns ROOT [TAILNET]: run dnscrypt-setup.sh's install_nm_global_dns; prints the conf.
global_dns() {
  local body
  body="$(fn "$SEC/dnscrypt-setup.sh" install_nm_global_dns)"
  bash -c 'warn(){ echo "WARN $*" >&2; }; '"$body"$'\n''install_nm_global_dns "$1" "$2"' _ "$1" "${2:-}" 2>/dev/null
}
NM_CONF=etc/NetworkManager/conf.d/90-dnscrypt-global-dns.conf

@test "privacy and ops packages are installed" {
  local pkg
  for pkg in pacman-contrib mat2 perl-image-exiftool bleachbit usbguard dnscrypt-proxy; do
    grep -qx "$pkg" "$ROOT/packages/pacman.txt" || {
      echo "pacman.txt is missing $pkg"
      return 1
    }
  done
}

@test "setup scripts exist and parse" {
  local f
  for f in ops-hygiene.sh usbguard-setup.sh dnscrypt-setup.sh network-dns-setup.sh; do
    bash -n "$SEC/$f"
  done
}

@test "install.sh and post-update.sh run ops-hygiene.sh" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q ops-hygiene.sh <(stageb_source "$ROOT")
  grep -q ops-hygiene.sh "$ROOT/provision/scripts/post-update.sh"
}

@test "network-dns-setup.sh honors PRIMARY_DNS6" {
  grep -q PRIMARY_DNS6 "$SEC/network-dns-setup.sh"
}

@test "usbguard-setup: policy before enable, correct hints, GNOME D-Bus service" {
  grep -q 'sudo usbguard generate-policy' "$SEC/usbguard-setup.sh"
  # list-devices takes no -p; allow-device does.
  grep -q 'list-devices && sudo usbguard allow-device' "$SEC/usbguard-setup.sh"
  run grep -q 'list-devices -p' "$SEC/usbguard-setup.sh"
  [[ $status -eq 1 ]]
  grep -q usbguard-dbus.service "$SEC/usbguard-setup.sh"
  grep -q 'sudo bash -euo pipefail -c' "$SEC/usbguard-setup.sh"
}

@test "ensure_ipc_wheel_group: an empty IPCAllowedGroups becomes wheel, mode stays 0600" {
  printf 'IPCAllowedGroups=\n' >"$T/c"
  wheel_group "$T/c"
  grep -qx IPCAllowedGroups=wheel "$T/c"
  [[ $(stat -c %a "$T/c") == 600 ]]
}

@test "ensure_ipc_wheel_group appends wheel once (not fooled by wheel-extra)" {
  printf 'IPCAllowedGroups=plugdev wheel-extra\n' >"$T/c"
  wheel_group "$T/c"
  grep -qx 'IPCAllowedGroups=plugdev wheel-extra wheel' "$T/c"
  wheel_group "$T/c"
  grep -qx 'IPCAllowedGroups=plugdev wheel-extra wheel' "$T/c"
}

@test "ensure_ipc_wheel_group keeps a leading-space wheel and adds a missing key" {
  printf 'IPCAllowedGroups= wheel\n' >"$T/lead"
  wheel_group "$T/lead"
  grep -qx 'IPCAllowedGroups= wheel' "$T/lead"
  printf 'PresentDevicePolicy=apply-policy\n' >"$T/missing"
  wheel_group "$T/missing"
  grep -qx IPCAllowedGroups=wheel "$T/missing"
}

@test "dnscrypt listens on 127.0.0.1 and ::1, and NM IPv6 points at ::1" {
  grep -q "listen_addresses = \\['127.0.0.1:53', '\\[::1\\]:53'\\]" "$SEC/dnscrypt-setup.sh"
  grep -q 'PRIMARY_DNS6=::1' "$SEC/dnscrypt-setup.sh"
  grep -q 'install_nm_global_dns "" "\$_ts"' "$SEC/dnscrypt-setup.sh"
}

@test "NM global DNS sends every connection to dnscrypt (no DHCP DNS fallback)" {
  global_dns "$T/r"
  cat "$T/r/$NM_CONF"
  grep -qx '\[global-dns-domain-\*\]' "$T/r/$NM_CONF"
  grep -qx 'servers=127.0.0.1,::1' "$T/r/$NM_CONF"
  [[ $(stat -c %a "$T/r/$NM_CONF") == 644 ]]
}

@test "NM global DNS keeps Tailscale MagicDNS for the tailnet suffix" {
  global_dns "$T/r" tail1234.ts.net
  cat "$T/r/$NM_CONF"
  grep -qx '\[global-dns-domain-tail1234.ts.net\]' "$T/r/$NM_CONF"
  grep -qx servers=100.100.100.100 "$T/r/$NM_CONF"
  grep -qx searches=tail1234.ts.net "$T/r/$NM_CONF"
  grep -qx 'servers=127.0.0.1,::1' "$T/r/$NM_CONF"
  if command -v NetworkManager >/dev/null 2>&1; then
    : >"$T/main.conf"
    NetworkManager --print-config --config="$T/main.conf" --config-dir="$T/r/etc/NetworkManager/conf.d" 2>&1 \
      | grep -qx '\[global-dns-domain-tail1234.ts.net\]'
  fi
}

@test "NM global DNS ignores a bogus tailnet suffix (config injection)" {
  global_dns "$T/r" $'evil.com\n[main]\ndns=none'
  run grep -E 'evil|dns=none|100\.100' "$T/r/$NM_CONF"
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "GNOME: no notification content on the lock screen, no media autorun" {
  python3 - "$ROOT/desktop/gnome/dconf/user.conf" <<'PY'
import configparser, sys
c = configparser.ConfigParser(strict=False, interpolation=None); c.read(sys.argv[1])
ok = c.get("org/gnome/desktop/notifications", "show-in-lock-screen", fallback="") == "false" \
     and c.get("org/gnome/desktop/media-handling", "autorun-never", fallback="") == "true"
sys.exit(0 if ok else 1)
PY
}

@test "bash makes the secrets env owner-only before sourcing it (as zsh does)" {
  awk '/chmod 600 ~\/.config\/secrets\/env/{c=NR} /source ~\/.config\/secrets\/env/{s=NR} END{exit !(c && s && c < s)}' \
    "$ROOT/stow/bash/.bashrc"
}

@test "backup-gsettings keeps the enforced privacy keys and other keys verbatim" {
  mkdir -p "$T/bin"
  cat >"$T/bin/dconf" <<'STUB'
#!/bin/sh
cat <<'DUMP'
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/a.png'

[org/gnome/desktop/privacy]
remember-recent-files=true

[org/gnome/settings-daemon/plugins/color]
night-light-enabled=true
night-light-last-coordinates=(48.85, 2.35)

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0]
binding='<Super>Return'
command='kitty -e sh -c "a:b; c=d"'
DUMP
STUB
  chmod +x "$T/bin/dconf"
  PATH="$T/bin:$PATH" GSETTINGS_OUT="$T/user.conf" bash "$ROOT/desktop/scripts/backup-gsettings.sh" >/dev/null
  cat "$T/user.conf"
  local kv
  for kv in show-in-lock-screen=false autorun-never=true remember-recent-files=false \
    report-technical-problems=false send-software-usage-stats=false; do
    grep -qx "$kv" "$T/user.conf"
  done
  grep -qxF "picture-uri='file:///usr/share/backgrounds/a.png'" "$T/user.conf"
  grep -qxF "command='kitty -e sh -c \"a:b; c=d\"'" "$T/user.conf"
  grep -qxF "binding='<Super>Return'" "$T/user.conf"
  grep -qx night-light-enabled=true "$T/user.conf"
  # The night-light geolocation is never exported.
  run grep -q night-light-last-coordinates "$T/user.conf"
  [[ $status -eq 1 ]]
}

@test "tracked dconf has no night-light geolocation" {
  run grep -rq night-light-last-coordinates "$ROOT/desktop/gnome/dconf/"
  [[ $status -eq 1 ]]
}
