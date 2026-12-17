#!/usr/bin/env bats
# Chameleon: Zen policy, foxcage config, LibreWolf sideload, importable settings. No network.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
  CHAM="$ROOT/security/browsers/chameleon"
  GUID='{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}'
  LW="$H/.var/app/io.gitlab.librewolf-community"
  PROF="$LW/config/librewolf/librewolf/abc.default"
  mkdir -p "$PROF" "$T/stub"
  touch "$PROF/prefs.js"
  printf 'xpi' >"$T/xpi"
  # flatpak: LibreWolf "installed". curl: serve the fixture, log each call.
  printf '#!/bin/sh\nexit 0\n' >"$T/stub/flatpak"
  cat >"$T/stub/curl" <<EOF
#!/usr/bin/env bash
out=
while ((\$#)); do case \$1 in -o) out=\$2; shift 2 ;; *) shift ;; esac; done
echo call >>"$T/curl.log"
cp "$T/xpi" "\$out"
EOF
  chmod +x "$T/stub/"*
}

# deploy [ENV=VALUE…]: run deploy_librewolf_chameleon against the fake HOME.
deploy() {
  env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" \
    CHAMELEON_XPI_SHA256="$(sha256sum "$T/xpi" | awk '{print $1}')" "$@" \
    bash -c 'source "$REPO_ROOT/security/lib/browsers.sh"; deploy_librewolf_chameleon' 2>&1
}

@test "LibreWolf: sideloads into profiles with prefs.js" {
  run deploy
  [ "$status" -eq 0 ]
  cmp -s "$T/xpi" "$PROF/extensions/$GUID.xpi"
}

@test "LibreWolf: legacy .librewolf profile layout is used when it has profiles.ini" {
  legacy="$LW/.librewolf/old.default"
  mkdir -p "$legacy"
  touch "$legacy/prefs.js" "$LW/.librewolf/profiles.ini"
  run deploy
  [ "$status" -eq 0 ]
  [ -f "$legacy/extensions/$GUID.xpi" ]
  [ ! -e "$PROF/extensions/$GUID.xpi" ]
}

@test "LibreWolf: never overwrites an existing (auto-updated) XPI" {
  mkdir -p "$PROF/extensions"
  printf 'newer' >"$PROF/extensions/$GUID.xpi"
  run deploy
  [ "$status" -eq 0 ]
  [ "$(cat "$PROF/extensions/$GUID.xpi")" = newer ]
  [ ! -e "$T/curl.log" ]
}

@test "LibreWolf: SHA-256 mismatch installs nothing" {
  run deploy CHAMELEON_XPI_SHA256=0000
  [ "$status" -ne 0 ]
  [[ $output == *"SHA-256 mismatch"* ]]
  [ ! -e "$PROF/extensions/$GUID.xpi" ]
}

@test "LibreWolf: user.js enables sideloads once, keeps existing prefs" {
  printf 'user_pref("mine", 1);\n' >"$PROF/user.js"
  run deploy
  run deploy
  [ "$status" -eq 0 ]
  [ "$(grep -c 'autoDisableScopes", 14); // browser-hardening.sh: Chameleon sideload' "$PROF/user.js")" -eq 1 ]
  grep -qx 'user_pref("mine", 1);' "$PROF/user.js"
  # The sideload pref lives in user.js (verified); keep it out of the shared overrides.
  run grep -q autoDisableScopes "$ROOT/security/browsers/librewolf/librewolf.overrides.cfg"
  [ "$status" -ne 0 ]
}

@test "Zen policy force-installs Chameleon by GUID" {
  run jq -r --arg g "$GUID" '.policies.ExtensionSettings[$g].installation_mode' \
    "$ROOT/security/browsers/policies/zen-policies.json"
  [ "$output" = force_installed ]
}

@test "foxcage config installs chameleon-ext and mounts ~/Downloads for the import" {
  grep -qx 'extensions = \["chameleon-ext"\]' "$ROOT/stow/foxcage/.config/foxcage/config.toml"
  grep -qx 'downloads_dir = "~/Downloads"' "$ROOT/stow/foxcage/.config/foxcage/config.toml"
}

@test "settings files: same keys, version matches the pinned XPI" {
  pinned="$(sed -n 's/.*chameleon_ext-\([0-9.]*\)\.xpi.*/\1/p' "$ROOT/security/lib/browsers.sh")"
  for f in "$CHAM"/chameleon-settings*.json; do
    [ "$(jq -r .version "$f")" = "$pinned" ]
  done
  [ "$(jq -S '[paths]' "$CHAM/chameleon-settings.json")" = \
    "$(jq -S '[paths]' "$CHAM/chameleon-settings-librewolf.json")" ]
}

@test "LibreWolf settings leave fingerprinting to RFP (no spoofing)" {
  run jq -e '.profile.selected == "none" and .options.screenSize == "default"
    and .options.timeZone == "default" and (.headers.spoofAcceptLang.enabled | not)
    and ([.options.spoofAudioContext, .options.spoofClientRects,
          .options.spoofFontFingerprint, .options.spoofMediaDevices] | any | not)' \
    "$CHAM/chameleon-settings-librewolf.json"
  [ "$status" -eq 0 ]
}

@test "browser-hardening fails when the Chameleon SHA-256 does not match" {
  # sudo: pretend /etc writes succeed without touching the host.
  printf '#!/bin/sh\nexit 0\n' >"$T/stub/sudo"
  chmod +x "$T/stub/sudo"
  run env -i PATH="$T/stub:$PATH" HOME="$H" CHAMELEON_XPI_SHA256=0000 \
    bash "$ROOT/security/scripts/browser-hardening.sh"
  [ "$status" -ne 0 ]
  [[ $output == *"SHA-256 mismatch"* ]]
  run env -i PATH="$T/stub:$PATH" HOME="$H" \
    CHAMELEON_XPI_SHA256="$(sha256sum "$T/xpi" | awk '{print $1}')" \
    bash "$ROOT/security/scripts/browser-hardening.sh"
  [ "$status" -eq 0 ]
}

@test "check.sh flags a LibreWolf profile without Chameleon" {
  run env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
    check_fail() { echo "FAIL: $*"; }
    source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  [[ $output == *"FAIL: LibreWolf profile without Chameleon: $PROF"* ]]
  mkdir -p "$PROF/extensions"
  touch "$PROF/extensions/$GUID.xpi"
  run env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
    check_fail() { echo "FAIL: $*"; }
    source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  [[ $output == *"FAIL: LibreWolf profile without Chameleon: $PROF"* ]]
  run deploy
  run env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
    check_fail() { echo "FAIL: $*"; }
    source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  [[ $output == *"✓ LibreWolf Chameleon: $PROF"* ]]
}

# fake_xpi: an XPI whose validator accepts exactly the current values of the
# Zen settings file (one rule per leaf), so a renamed key or bad value fails.
fake_xpi() {
  python3 -I - "$CHAM/chameleon-settings.json" "$CHAM/chameleon-settings-librewolf.json" "$T/fake.xpi" <<'PY'
import json, sys, zipfile
a, b, out = (json.load(open(sys.argv[1])), json.load(open(sys.argv[2])), sys.argv[3])
skip = {"version", "excluded", "ipRules", "whitelist.rules", "headers.spoofIP.rangeFrom",
        "headers.spoofIP.rangeTo", "profile.showProfileOnIcon"}
def leaves(d, p=""):
    for k, v in d.items():
        yield from leaves(v, f"{p}{k}.") if isinstance(v, dict) else [(f"{p}{k}", v)]
vals = {}
for d in (a, b):
    for k, v in leaves(d):
        if k not in skip:
            vals.setdefault(k, set()).add(json.dumps(v))
rules = []
for k, vs in vals.items():
    v = json.loads(next(iter(vs)))
    spec = '"boolean"' if isinstance(v, bool) else '"number"' if isinstance(v, (int, float)) \
        else "[" + ",".join(sorted(vs)) + "]"
    rules.append(f'["{k}",e.{k},{spec}]')
with zipfile.ZipFile(out, "w") as z:
    z.writestr("background.js", "let r=[" + ",".join(rules) + "];")
    z.writestr("manifest.json", json.dumps({"version": a["version"]}))
PY
}

@test "chameleon-validate: repo settings pass the committed rules, bad values fail" {
  run bash "$ROOT/security/scripts/chameleon-validate.sh"
  [ "$status" -eq 0 ]
  [[ $output == PASS:* ]]
  jq '.options.webSockets = "nope" | .options.renamedKey = true | .profile.selected = "randomDesktp"
      | .options.timeZone = "Mars/Base" | .whitelist.rules[0].id = "proton"' \
    "$CHAM/chameleon-settings.json" >"$T/bad.json"
  run bash "$ROOT/security/scripts/chameleon-validate.sh" "$T/bad.json"
  [ "$status" -ne 0 ]
  [[ $output == *"options.webSockets='nope' not allowed"* ]]
  [[ $output == *"options.renamedKey is not a Chameleon"* ]]
  [[ $output == *"profile.selected='randomDesktp' not allowed"* ]]
  [[ $output == *"options.timeZone='Mars/Base' not allowed"* ]]
  [[ $output == *"whitelist.rules[0].id='proton' must be a unique UUID"* ]]
}

@test "chameleon-validate: rules from another XPI than the pin are rejected" {
  run env CHAMELEON_XPI_SHA256=0000 bash "$ROOT/security/scripts/chameleon-validate.sh"
  [ "$status" -ne 0 ]
  [[ $output == *"make chameleon-refresh"* ]]
}

@test "chameleon-validate --refresh extracts rules from a (fake) XPI" {
  fake_xpi
  sha="$(sha256sum "$T/fake.xpi" | awk '{print $1}')"
  run env CHAMELEON_XPI_SHA256="$sha" CHAMELEON_RULES="$T/rules.json" \
    bash "$ROOT/security/scripts/chameleon-validate.sh" --refresh "$T/fake.xpi"
  [ "$status" -eq 0 ]
  [ "$(jq -r .xpi_sha256 "$T/rules.json")" = "$sha" ]
  [[ $output == *PASS:* ]]
  run env CHAMELEON_XPI_SHA256=0000 CHAMELEON_RULES="$T/rules.json" \
    bash "$ROOT/security/scripts/chameleon-validate.sh" --refresh "$T/fake.xpi"
  [ "$status" -ne 0 ]
  [[ $output == *"SHA-256 mismatch"* ]]
}
