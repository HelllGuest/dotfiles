#!/usr/bin/env bash
# firewalld-tailscale.sh — allow Tailscale interface + WireGuard port in firewalld.
# Exits nonzero when firewalld is missing/inactive or a rule command fails (the
# caller records the failure; run firewalld-lab-zones.sh first).
set -euo pipefail

command -v firewall-cmd >/dev/null 2>&1 || {
  echo "firewalld-tailscale: firewall-cmd missing — run security/scripts/firewalld-lab-zones.sh first" >&2
  exit 1
}
systemctl is-active --quiet firewalld 2>/dev/null || {
  echo "firewalld-tailscale: firewalld inactive — run security/scripts/firewalld-lab-zones.sh first" >&2
  exit 1
}

# Trusted mesh interface
if [[ -d /sys/class/net/tailscale0 ]]; then
  sudo firewall-cmd --permanent --zone=trusted --change-interface=tailscale0 || exit 1
  sudo firewall-cmd --zone=trusted --change-interface=tailscale0 || exit 1
fi
# WireGuard UDP used by Tailscale
sudo firewall-cmd --permanent --add-port=41641/udp || exit 1
sudo firewall-cmd --reload || exit 1
echo "✓ Tailscale firewalld rules applied"
