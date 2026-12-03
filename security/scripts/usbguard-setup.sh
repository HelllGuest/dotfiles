#!/usr/bin/env bash
# usbguard-setup.sh — allow currently plugged USB devices, then enable usbguard
#
# Generates /etc/usbguard/rules.conf from the live device set when empty/missing,
# so the keyboard/mouse you are using now stay allowed. Re-plug new devices
# later need: sudo usbguard list-devices && sudo usbguard allow-device <id> -p
#
# Usage:
#   bash security/scripts/usbguard-setup.sh
#   FORCE_REGEN=1 bash security/scripts/usbguard-setup.sh   # rewrite rules from present devices
#   SKIP_ENABLE=1 bash security/scripts/usbguard-setup.sh   # policy only

set -euo pipefail

RULES="${USBGUARD_RULES:-/etc/usbguard/rules.conf}"
DAEMON_CONF="${USBGUARD_CONF:-/etc/usbguard/usbguard-daemon.conf}"

say() { printf '→ %s\n' "$*"; }
warn() { echo "warning: $*" >&2; }
die() {
  echo "error: $*" >&2
  exit 1
}

# Idempotently grant group wheel IPC access in usbguard-daemon.conf so wheel
# users can inspect/allow devices and GNOME's USB protection bridge works smoothly.
ensure_ipc_wheel_group() {
  local conf="$1" tmp
  [[ -f $conf ]] || return 0
  if grep -qE '^IPCAllowedGroups=[[:space:]]*([^[:space:]]+[[:space:]]+)*wheel([[:space:]]|$)' "$conf"; then
    return 0
  fi
  tmp="$(mktemp)"
  if ! awk '
    /^IPCAllowedGroups=/ {
      val = substr($0, index($0, "=") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      print (val == "" ? "IPCAllowedGroups=wheel" : "IPCAllowedGroups=" val " wheel")
      found = 1
      next
    }
    { print }
    END { if (!found) print "IPCAllowedGroups=wheel" }
  ' "$conf" >"$tmp" || [[ ! -s $tmp ]]; then
    rm -f "$tmp"
    return 1
  fi
  if ! install -m 0600 -o root -g root "$tmp" "$conf" 2>/dev/null; then
    if ! { chmod 0600 "$tmp" && mv -f "$tmp" "$conf"; }; then
      rm -f "$tmp"
      return 1
    fi
  fi
  rm -f "$tmp"
}

if ! command -v usbguard >/dev/null 2>&1; then
  die "usbguard not installed — pacman -S usbguard (or ./install.sh)"
fi

# rules.conf is root:root 0600 — unprivileged [[ -f ]] lies; probe with sudo.
_rules_present=0
if sudo test -s "$RULES" 2>/dev/null; then
  _rules_present=1
fi

if [[ $_rules_present -eq 0 || ${FORCE_REGEN:-0} == 1 ]]; then
  say "generate allowlist from currently connected USB devices → $RULES"
  tmp="$(mktemp)"
  # shellcheck disable=SC2064
  trap 'rm -f "$tmp"' EXIT
  # Root sees the full USB set (HID used for this session included).
  if ! sudo usbguard generate-policy | tee "$tmp" >/dev/null; then
    die "usbguard generate-policy failed"
  fi
  if [[ ! -s $tmp ]]; then
    die "generate-policy produced empty rules — abort (would lock out USB)"
  fi
  sudo install -d -m 0750 -o root -g root /etc/usbguard
  sudo install -m 0600 -o root -g root "$tmp" "$RULES"
  rm -f "$tmp"
  trap - EXIT
else
  say "keep existing $RULES (FORCE_REGEN=1 to rewrite)"
fi

if sudo test -f "$DAEMON_CONF" 2>/dev/null; then
  say "ensure IPCAllowedGroups includes wheel in $DAEMON_CONF"
  _ipc_before="$(sudo grep -E '^IPCAllowedGroups=' "$DAEMON_CONF" 2>/dev/null || true)"
  sudo bash -euo pipefail -c "$(declare -f ensure_ipc_wheel_group)"$'\n''ensure_ipc_wheel_group "$1"' _ "$DAEMON_CONF" \
    || warn "could not update IPCAllowedGroups in $DAEMON_CONF"
  _ipc_after="$(sudo grep -E '^IPCAllowedGroups=' "$DAEMON_CONF" 2>/dev/null || true)"
else
  _ipc_before=""
  _ipc_after=""
fi

if [[ "${SKIP_ENABLE:-0}" != 1 ]]; then
  say "enable --now usbguard.service"
  sudo systemctl enable --now usbguard.service \
    || die "could not enable usbguard"
  if [[ $_ipc_before != "$_ipc_after" ]]; then
    sudo systemctl restart usbguard.service || true
  fi
  if systemctl list-unit-files usbguard-dbus.service >/dev/null 2>&1; then
    say "enable --now usbguard-dbus.service (GNOME USB protection)"
    sudo systemctl enable --now usbguard-dbus.service \
      || warn "could not enable usbguard-dbus.service"
  fi
  systemctl is-active --quiet usbguard \
    && echo "✓ usbguard active" \
    || warn "usbguard enabled but not active — check: journalctl -u usbguard"
else
  echo "✓ rules ready (SKIP_ENABLE=1 — not starting service)"
fi

echo "  new device: sudo usbguard list-devices && sudo usbguard allow-device <id> -p (or without sudo for wheel)"
unset -v _rules_present _ipc_before _ipc_after
