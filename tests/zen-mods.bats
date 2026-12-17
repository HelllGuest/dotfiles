#!/usr/bin/env bats
# deploy_zen_mods (store layout, refusals, user choices kept), its check and uninstall. No network.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
  PROF="$H/.var/app/app.zen_browser.zen/.zen/abc.Default"
  RAW="https://raw.githubusercontent.com/zen-browser/theme-store/main/themes"
  mkdir -p "$PROF" "$T/stub" "$T/web"
  touch "$PROF/prefs.js"
  # Fixture store: every mod in mods.txt with clean CSS.
  while read -r id name; do
    fixture_mod "$id" "$name" '#x { color: red }'
  done < <(grep -v '^[[:space:]]*#' "$ROOT/security/browsers/zen/mods.txt")
  # curl: serve $T/web/<url with / → _>, log each URL; missing file → curl error 22.
  cat >"$T/stub/curl" <<EOF
#!/usr/bin/env bash
out=; url=
while ((\$#)); do case \$1 in -o) out=\$2; shift 2 ;; --proto | --tlsv1.2) [[ \$1 == --proto ]] && shift; shift ;; -*) shift ;; *) url=\$1; shift ;; esac; done
echo "\$url" >>"$T/urls"
f="$T/web/\${url//\//_}"
[[ -f \$f ]] || exit 22
if [[ -n \$out ]]; then cp "\$f" "\$out"; else cat "\$f"; fi
EOF
  chmod +x "$T/stub/curl"
  # flatpak: no running apps unless a test says otherwise (never the host's flatpak ps).
  printf '#!/bin/sh\nexit 0\n' >"$T/stub/flatpak"
  chmod +x "$T/stub/flatpak"
}

# fixture_mod ID NAME CSS [STYLE_URL]: store theme.json + files for one mod.
fixture_mod() {
  local id=$1 name=$2 css=$3 style=${4:-$RAW/$1/chrome.css}
  k() { printf '%s/%s' "$T/web" "${1//\//_}"; }
  printf '{"id":"%s","name":"%s","version":"1.0.0","style":"%s","readme":"%s","preferences":null}\n' \
    "$id" "$name" "$style" "$RAW/$id/readme.md" >"$(k "https://zen-browser.github.io/theme-store/themes/$id/theme.json")"
  printf '%s\n' "$css" >"$(k "$style")"
  printf '# %s\n' "$name" >"$(k "$RAW/$id/readme.md")"
}

deploy() {
  env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" \
    bash -c 'source "$REPO_ROOT/security/lib/browsers.sh"; deploy_zen_mods' 2>&1
}

ids() { grep -v '^[[:space:]]*#' "$ROOT/security/browsers/zen/mods.txt" | awk '{print $1}'; }

@test "installs every listed mod the way Zen's store does" {
  run deploy
  [ "$status" -eq 0 ]
  for id in $(ids); do
    [ "$(jq -r --arg id "$id" '.[$id].enabled' "$PROF/zen-themes.json")" = true ]
    [ -s "$PROF/chrome/zen-themes/$id/chrome.css" ]
    [ -s "$PROF/chrome/zen-themes/$id/readme.md" ]
  done
}

@test "leaves mods already in zen-themes.json alone (user disabled one)" {
  id="$(ids | head -1)"
  printf '{"%s":{"id":"%s","enabled":false}}\n' "$id" "$id" >"$PROF/zen-themes.json"
  run deploy
  [ "$status" -eq 0 ]
  [ "$(jq -r --arg id "$id" '.[$id].enabled' "$PROF/zen-themes.json")" = false ]
  run grep -q "themes/$id/theme.json" "$T/urls"
  [ "$status" -ne 0 ]
}

@test "refuses CSS that loads remote resources" {
  id="$(ids | head -1)"
  fixture_mod "$id" Evil '#x { background: url("https://tracker.example/p.png") }'
  run deploy
  [ "$status" -ne 0 ]
  [[ $output == *"loads remote resources"* ]]
  [ "$(jq --arg id "$id" 'has($id)' "$PROF/zen-themes.json")" = false ]
  [ ! -e "$PROF/chrome/zen-themes/$id" ]
}

@test "refuses files hosted outside the official store repo" {
  id="$(ids | head -1)"
  fixture_mod "$id" Moved '#x {}' "https://evil.example/$id/chrome.css"
  run deploy
  [ "$status" -ne 0 ]
  [[ $output == *"cannot fetch chrome.css"* ]]
  run grep -q evil.example "$T/urls"
  [ "$status" -ne 0 ]
}

@test "skips a profile whose zen-themes.json is not a JSON object" {
  printf 'garbage' >"$PROF/zen-themes.json"
  run deploy
  [ "$status" -ne 0 ]
  [ "$(cat "$PROF/zen-themes.json")" = garbage ]
}

@test "check.sh reports missing then installed mods" {
  printf '{}\n' >"$PROF/zen-themes.json"
  chk() {
    env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
      check_fail() { echo "FAIL: $*"; }
      source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  }
  run chk
  [[ $output == *"FAIL: Zen mod Container Halo missing"* ]]
  deploy
  run chk
  [[ $output == *"✓ Zen mod Container Halo"* ]]
}

@test "uninstall removes only the repo's mods" {
  deploy
  jq '.["11111111-2222-3333-4444-555555555555"] = {"name": "mine"}' "$PROF/zen-themes.json" >"$T/db"
  mv "$T/db" "$PROF/zen-themes.json"
  # Isolated like tests/uninstall.bats: a real XDG_* path would let uninstall.sh delete host files.
  export XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" XDG_STATE_HOME="$H/.local/state"
  unset XDG_CACHE_HOME
  # shellcheck source=lib/isolation.sh
  source "$ROOT/tests/lib/isolation.sh"
  HOME="$H" require_isolated "$T"
  env HOME="$H" SYSTEM_ROOT="$T/sysroot" PATH="$T/stub:$PATH" \
    "$ROOT/uninstall.sh" --only browsers --yes </dev/null >/dev/null 2>&1
  [ "$(jq -c 'keys' "$PROF/zen-themes.json")" = '["11111111-2222-3333-4444-555555555555"]' ]
  for id in $(ids); do [ ! -e "$PROF/chrome/zen-themes/$id" ]; done
  # Rebuilt stylesheet: the repo mods' CSS no longer loads at startup.
  [ -s "$PROF/chrome/zen-themes.css" ]
  run grep -c '/\* Name: ' "$PROF/chrome/zen-themes.css"
  [ "$output" -eq 0 ]
}

apply() {
  env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" P="$PROF/" \
    bash -c 'source "$REPO_ROOT/security/lib/browsers.sh"; zen_mods_apply "$P"' 2>&1
}

@test "writes zen-themes.css like Zen: enabled mods only, header and footer" {
  deploy
  first="$(ids | head -1)"
  jq --arg id "$first" '.[$id].enabled = false' "$PROF/zen-themes.json" >"$T/db"
  mv "$T/db" "$PROF/zen-themes.json"
  run apply
  [ "$status" -eq 0 ]
  css="$PROF/chrome/zen-themes.css"
  head -1 "$css" | grep -qx '/\* Zen Mods - Generated by ZenMods\.'
  tail -1 "$css" | grep -qx '/\* End of Zen Mods \*/'
  run grep -cF '/* Name: ' "$css"
  [ "$output" -eq $(($(ids | wc -l) - 1)) ]
  run grep -qF "/* Name: $(jq -r --arg id "$first" '.[$id].name' "$PROF/zen-themes.json") */" "$css"
  [ "$status" -ne 0 ]
}

@test "sets missing mod pref defaults like Zen, keeps user values, idempotent" {
  deploy
  ln -s 127.0.0.1:+1 "$PROF/lock" # stale lock from a closed Zen
  id="$(ids | head -1)"
  printf '%s\n' '[{"property":"a.str","type":"dropdown","defaultValue":"gradient"},
    {"property":"a.num","type":"string","defaultValue":0},
    {"property":"a.box","type":"checkbox","defaultValue":true},
    {"property":"a.null","type":"checkbox","defaultValue":null},
    {"property":"a.mine","type":"dropdown","defaultValue":"x"}]' \
    >"$PROF/chrome/zen-themes/$id/preferences.json"
  printf 'user_pref("a.mine", "kept");\n' >"$PROF/prefs.js"
  apply
  run apply
  [ "$status" -eq 0 ]
  [ "$(cat "$PROF/prefs.js")" = 'user_pref("a.mine", "kept");
user_pref("a.str", "gradient");
user_pref("a.num", "0");
user_pref("a.box", true);' ]
}

@test "while Zen runs (flatpak ps): stylesheet written, prefs.js untouched, run not failed" {
  deploy
  id="$(ids | head -1)"
  printf '[{"property":"a.str","type":"dropdown","defaultValue":"x"}]\n' \
    >"$PROF/chrome/zen-themes/$id/preferences.json"
  : >"$PROF/prefs.js"
  ln -s 127.0.0.1:+1 "$PROF/lock" # stale lock alone must not count as running
  printf '#!/bin/sh\n[ "$1" = ps ] && echo app.zen_browser.zen\nexit 0\n' >"$T/stub/flatpak"
  chmod +x "$T/stub/flatpak"
  rm -f "$PROF/chrome/zen-themes.css"
  run apply
  [ "$status" -eq 0 ]
  [[ $output == *"Zen is running"* ]]
  [ ! -s "$PROF/prefs.js" ]
  [ -s "$PROF/chrome/zen-themes.css" ]
}

@test "refuses image-set() with a remote URL" {
  id="$(ids | head -1)"
  fixture_mod "$id" Evil '#x { background: image-set("https://tracker.example/p.png" 1x) }'
  run deploy
  [ "$status" -ne 0 ]
  [[ $output == *"loads remote resources"* ]]
}

@test "check.sh flags a mod Zen updated to load remote CSS, and an inactive mod" {
  deploy
  chk() {
    env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
      check_fail() { echo "FAIL: $*"; }
      source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  }
  id="$(jq -r 'to_entries[] | select(.value.name == "Container Halo") | .key' "$PROF/zen-themes.json")"
  printf '@import "https://x.example/a.css";\n' >>"$PROF/chrome/zen-themes/$id/chrome.css"
  : >"$PROF/chrome/zen-themes.css"
  run chk
  [[ $output == *"FAIL: Zen mod Container Halo now loads remote resources"* ]]
  [[ $output == *"FAIL: Zen mod No Top Sites not in zen-themes.css, so inactive"* ]]
}

@test "creates chrome/ when missing; reports an unwritable stylesheet" {
  printf '{}\n' >"$PROF/zen-themes.json"
  run apply
  [ "$status" -eq 0 ]
  [ -s "$PROF/chrome/zen-themes.css" ]
  rm -rf "$PROF/chrome"
  : >"$PROF/chrome" # a file where the dir should be
  run apply
  [ "$status" -ne 0 ]
  [[ $output == *"cannot write"* ]]
}

@test "check.sh flags missing mod pref defaults, then passes once set" {
  deploy
  id="$(ids | head -1)"
  printf '[{"property":"a.str","type":"dropdown","defaultValue":"x"}]\n' \
    >"$PROF/chrome/zen-themes/$id/preferences.json"
  : >"$PROF/prefs.js"
  chk() {
    env -i PATH="$T/stub:$PATH" HOME="$H" REPO_ROOT="$ROOT" bash -c '
      check_fail() { echo "FAIL: $*"; }
      source "$REPO_ROOT/scripts/check.d/55-browsers.sh"' 2>&1
  }
  run chk
  [[ $output == *'FAIL: Zen mod pref defaults missing'*'a.str", "x"'* ]]
  apply
  run chk
  [[ $output == *"✓ Zen mod pref defaults set"* ]]
}
