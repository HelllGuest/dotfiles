#!/usr/bin/env bash
# browser-hardening.sh — deploy Chromium-family policies + Zen/LibreWolf prefs + verify flatpaks

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/browsers.sh
source "$REPO_ROOT/security/lib/browsers.sh"

echo "→ Browser privacy hardening..."

etc_ok=0
deploy_browser_policies && etc_ok=1 || true
verify_browser_flatpaks

cat <<'EOF'

Browser telemetry debloat:
  • Google Chrome  — /etc/opt/chrome/policies/managed/00-privacy.json
  • Brave          — /etc/brave/policies/managed/00-privacy.json (Flatpak launcher links it via host-etc)
  • Zen            — user.js per profile (balanced hardening); mods from zen/mods.txt; Flatpak systemconfig policies; /etc/firefox/policies
  • LibreWolf      — upstream policies + librewolf.overrides.cfg + Chameleon XPI per profile
  • Chameleon      — import settings once per browser: security/browsers/chameleon/README.md

Verify: chrome://policy  brave://policy  about:policies (Zen/LibreWolf)
Restart browsers after policy deploy.
EOF

# Non-zero if the /etc layer or a user-layer step (Chameleon SHA-256) failed; the rest still ran.
[[ "$etc_ok" -eq 1 ]]
