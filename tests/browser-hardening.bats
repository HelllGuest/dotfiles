#!/usr/bin/env bats
# Balanced browser hardening: key prefs/policies present, Chameleon-compatible, deploy paths.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  B="$ROOT/security/browsers"
}

@test "Zen user.js: balanced hardening prefs" {
  for p in '"dom.security.https_only_mode", true' '"network.trr.mode", 5' \
    '"browser.contentblocking.category", "strict"' '"network.http.referer.XOriginTrimmingPolicy", 2' \
    '"network.prefetch-next", false' '"network.http.speculative-parallel-limit", 0' \
    '"browser.search.suggest.enabled", false' '"browser.formfill.enable", false' \
    '"browser.safebrowsing.downloads.remote.enabled", false' '"network.IDN_show_punycode", true' \
    '"pdfjs.enableScripting", false' '"privacy.userContext.enabled", true'; do
    grep -qF "user_pref($p);" "$B/zen/user.js"
  done
}

@test "Zen user.js keeps Safe Browsing and leaves RFP to Chameleon" {
  run grep -q 'privacy.resistFingerprinting' "$B/zen/user.js"
  [ "$status" -ne 0 ]
  run grep -qE 'safebrowsing\.(malware|phishing)\.enabled", false' "$B/zen/user.js"
  [ "$status" -ne 0 ]
}

@test "Chromium base: HTTPS-only, standard Safe Browsing, Privacy Sandbox off, system DNS" {
  run jq -e '.HttpsOnlyMode == "force_enabled" and .SafeBrowsingProtectionLevel == 1
    and .SafeBrowsingExtendedReportingEnabled == false and .DnsOverHttpsMode == "off"
    and .BlockThirdPartyCookies and .NetworkPredictionOptions == 2
    and ([.PrivacySandboxPromptEnabled, .PrivacySandboxAdTopicsEnabled,
          .PrivacySandboxSiteEnabledAdsEnabled, .PrivacySandboxAdMeasurementEnabled] | all(. == false))' \
    "$B/policies/chromium-base.json"
  [ "$status" -eq 0 ]
}

@test "LibreWolf overrides deploy to .librewolf, the only path Flatpak LibreWolf reads" {
  H="$BATS_TEST_TMPDIR/home"
  mkdir -p "$BATS_TEST_TMPDIR/stub" "$H/.var/app/io.gitlab.librewolf-community/config/librewolf/librewolf"
  printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/stub/flatpak"
  chmod +x "$BATS_TEST_TMPDIR/stub/flatpak"
  run env -i PATH="$BATS_TEST_TMPDIR/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c \
    'source "$REPO_ROOT/security/lib/browsers.sh"; deploy_librewolf_overrides'
  [ "$status" -eq 0 ]
  cmp -s "$B/librewolf/librewolf.overrides.cfg" \
    "$H/.var/app/io.gitlab.librewolf-community/.librewolf/librewolf.overrides.cfg"
  [ ! -e "$H/.var/app/io.gitlab.librewolf-community/config/librewolf/librewolf/librewolf.overrides.cfg" ]
}

# brave_override CONTENT: run remove_stale_brave_override against a stub flatpak that
# shows CONTENT and logs calls to $BATS_TEST_TMPDIR/flatpak.log.
brave_override() {
  mkdir -p "$BATS_TEST_TMPDIR/stub"
  printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/override"
  cat >"$BATS_TEST_TMPDIR/stub/flatpak" <<EOF
#!/bin/sh
echo "\$*" >>"$BATS_TEST_TMPDIR/flatpak.log"
[ "\$2" = --user ] && [ "\$3" = --show ] && cat "$BATS_TEST_TMPDIR/override"
exit 0
EOF
  chmod +x "$BATS_TEST_TMPDIR/stub/flatpak"
  env -i PATH="$BATS_TEST_TMPDIR/stub:$PATH" HOME=/h REPO_ROOT="$ROOT" \
    bash -c 'source "$REPO_ROOT/security/lib/browsers.sh"; remove_stale_brave_override'
}

@test "stale Brave override is reset only when it holds nothing else" {
  brave_override $'[Context]\nfilesystems=/etc/brave/policies:ro;'
  grep -qx 'override --user --reset com.brave.Browser' "$BATS_TEST_TMPDIR/flatpak.log"
  rm "$BATS_TEST_TMPDIR/flatpak.log"
  brave_override $'[Context]\nfilesystems=/etc/brave/policies:ro;xdg-music;'
  run grep -q -- --reset "$BATS_TEST_TMPDIR/flatpak.log"
  [ "$status" -ne 0 ]
}
