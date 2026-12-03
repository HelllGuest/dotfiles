#!/usr/bin/env bats
# vpn-location-sync runs as root (NM dispatcher; pkexec without a password via
# 50-vpn-location-sync.rules). Root must never read user-writable geolocation
# files, and network data written to /etc must be validated.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/security/scripts/vpn-location-sync.sh"
  EXT="$ROOT/stow/proton-vpn/.local/share/gnome-shell/extensions/proton-vpn@helllguest"
  T="$BATS_TEST_TMPDIR"
}

# root_block: the script's EUID == 0 branch (fail-closed slice).
root_block() {
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  extract_range "$SCRIPT" '^if \(\( ?EUID == 0 ?\)\); then$' '^else$'
}

# The root path is fixed (no env override in a root script): run a copy whose
# fixed paths point into $T, as uid 0 inside a user namespace.
setup_root() {
  unshare -r true 2>/dev/null || skip "unprivileged user namespaces unavailable"
  mkdir -p "$T/bin" "$T/share" "$T/etc" "$T/home/u/dotfiles/system/etc"
  sed -e "s#^INSTALLED_HOME_GEO=.*#INSTALLED_HOME_GEO=\"$T/share/home.geolocation\"#" \
    -e "s#^GEO_FILE=.*#GEO_FILE=\"$T/etc/geolocation\"#" \
    -e "s#^CURL=/usr/bin/curl\$#CURL=$T/bin/curl#" "$SCRIPT" >"$T/sync.sh"
  # On failure: the variable names changed, update the sed above.
  grep -q "$T/share/home.geolocation" "$T/sync.sh"
  grep -q "$T/etc/geolocation" "$T/sync.sh"
  grep -q "^CURL=$T/bin/curl" "$T/sync.sh"
  printf 'SECRET-ROOT-ONLY\n' >"$T/secret"
  chmod 600 "$T/secret"
  printf '# installed\n10.0\n20.0\n5\n1000\n' >"$T/share/home.geolocation"
  printf '# tracked\n1.0\n2.0\n5\n1000\n' >"$T/home/u/dotfiles/system/etc/geolocation"
  ln -s "$T/secret" "$T/home/u/dotfiles/system/etc/geolocation.local"
  cat >"$T/bin/ip" <<'S'
#!/bin/sh
[ -n "$VPN_UP" ] && echo "5: proton0: <POINTOPOINT,NOARP,UP,LOWER_UP> mtu 1420"
exit 0
S
  # NM may report the VPN connected while proton0 carries no traffic (no LOWER_UP).
  printf '#!/bin/sh\n[ -n "$NM_UP" ] && { echo "GENERAL.STATE:100 (connected)"; exit 0; }\nexit 1\n' >"$T/bin/nmcli"
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/systemctl"
  cat >"$T/bin/curl" <<'S'
#!/bin/sh
case " $* " in *" --interface proton0 "*) printf '%s' "$FAKE_JSON"; exit 0 ;; esac
echo "unbound lookup: $*" >>"$CURL_LOG"; exit 0
S
  chmod +x "$T"/bin/*
}
# vpn_sync ACTION [VAR=value…]: run the retargeted copy as root in a user namespace.
vpn_sync() {
  local action=$1
  shift
  unshare -r env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home/u" PKEXEC_UID="$(id -u)" \
    USER=u DOTFILES_ROOT="$T/home/u/dotfiles" CURL_LOG="$T/curl.log" "$@" bash "$T/sync.sh" "$action" 2>&1
}

@test "script parses" {
  bash -n "$SCRIPT"
}

@test "Proton VPN extension falls back to security/scripts/vpn-location-sync.sh" {
  grep -q 'dotfiles/security/scripts/vpn-location-sync.sh' "$EXT/extension.js"
  run grep -q 'dotfiles/scripts/vpn-location-sync.sh' "$EXT/extension.js"
  [[ $status -eq 1 ]]
}

@test "extension claims match behavior (Fastest opens the app, connect uses NM profiles)" {
  grep -q "Open app for Fastest…" "$EXT/extension.js"
  # The extension cannot pick the fastest server.
  run grep -q "Connect to Fastest" "$EXT/extension.js"
  [[ $status -eq 1 ]]
  grep -q "do not call Proton's connect API" "$EXT/metadata.json"
  grep -q "Open app for Fastest opens the official app" "$EXT/metadata.json"
}

@test "root branch uses only the root-owned installed copy" {
  run root_block
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $output == *INSTALLED_HOME_GEO* ]]
  run grep -E 'resolve_repo_root|REPO_ROOT|\$\{?HOME|home_dir|stow/' <<<"$output"
  echo "user/repo paths: $output"
  [[ $status -eq 1 ]]
}

@test "root branch rejects symlinked or non-root-owned home copies" {
  run root_block
  [[ $output == *'! -L "$INSTALLED_HOME_GEO"'* ]]
  [[ $output == *'stat -c %u "$INSTALLED_HOME_GEO"'* ]]
}

@test "root-script paths are fixed, not taken from the environment" {
  grep -qx 'INSTALLED_HOME_GEO="/usr/local/share/vpn-location-sync/home.geolocation"' "$SCRIPT"
  grep -qx 'CURL=/usr/bin/curl' "$SCRIPT"
  run grep -q 'VPN_LOCATION_CURL\|CURL="\${' "$SCRIPT"
  [[ $status -eq 1 ]]
}

@test "root restore reads the installed copy, never a user-planted symlink" {
  setup_root
  run vpn_sync down
  echo "$output"
  [[ $status -eq 0 ]]
  run grep -q SECRET "$T/etc/geolocation"
  [[ $status -eq 1 ]]
  grep -qx 10.0 "$T/etc/geolocation"
}

@test "a symlinked installed copy is refused and nothing is written" {
  setup_root
  mv "$T/share/home.geolocation" "$T/share/real"
  ln -s "$T/secret" "$T/share/home.geolocation"
  run vpn_sync down
  echo "$output"
  [[ $status -ne 0 ]]
  [[ ! -e $T/etc/geolocation ]]
}

@test "VPN coordinates are written, the label stays one line" {
  setup_root
  run vpn_sync up VPN_UP=1 FAKE_JSON='{"latitude":48.85,"longitude":2.35,"city":"Paris\nInjected","country_name":"FR"}'
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx 48.85 "$T/etc/geolocation"
  [[ $(grep -c . "$T/etc/geolocation") -eq 6 ]]
}

@test "a non-numeric latitude is rejected" {
  setup_root
  run vpn_sync up VPN_UP=1 FAKE_JSON='{"latitude":"1\n0.0","longitude":2}'
  echo "$output"
  [[ $status -ne 0 ]]
}

@test "an out-of-range latitude is rejected" {
  setup_root
  run vpn_sync up VPN_UP=1 FAKE_JSON='{"latitude":95.1,"longitude":2}'
  echo "$output"
  [[ $status -ne 0 ]]
}

@test "a tunnel without traffic: no lookup over the real egress, home coords replaced" {
  setup_root
  vpn_sync down >/dev/null
  grep -qx 10.0 "$T/etc/geolocation"
  run vpn_sync up NM_UP=1 FAKE_JSON='{"latitude":1,"longitude":2}'
  echo "$output"
  [[ ! -e $T/curl.log ]]
  # A failed lookup writes the neutral 0.0 placeholder, never leaves home coords.
  grep -qxF 0.0 "$T/etc/geolocation"
  run grep -qxF 10.0 "$T/etc/geolocation"
  [[ $status -eq 1 ]]
}
