#!/usr/bin/env bash
# Browser flatpak list + policy deploy helpers.

: "${REPO_ROOT:?REPO_ROOT must be set}"

BROWSERS_LIST="${REPO_ROOT}/packages/browsers.txt"
CHROMIUM_BASE="${REPO_ROOT}/security/browsers/policies/chromium-base.json"
# Brand overlays merged over chromium-base (missing file = base only).
CHROME_EXTRA="${REPO_ROOT}/security/browsers/policies/chrome-extra.json"
BRAVE_EXTRA="${REPO_ROOT}/security/browsers/policies/brave-extra.json"
ZEN_POLICY_SRC="${REPO_ROOT}/security/browsers/policies/zen-policies.json"
ZEN_USERJS_SRC="${REPO_ROOT}/security/browsers/zen/user.js"
ZEN_MODS_LIST="${REPO_ROOT}/security/browsers/zen/mods.txt"
ZEN_MODS_STORE="${ZEN_MODS_STORE:-https://zen-browser.github.io/theme-store/themes}"
ZEN_MODS_RAW="https://raw.githubusercontent.com/zen-browser/theme-store/main/themes"
# Mod CSS that fetches from the network (tracking pixels, fonts): url()/image()/image-set()
# with an http(s) URL, or @import. Shared by deploy_zen_mods and check.sh.
ZEN_MODS_REMOTE_RE='(url|image|image-set|-webkit-image-set)\(\s*["'"'"']?https?:|@import'
LIBREWOLF_OVERRIDES_SRC="${REPO_ROOT}/security/browsers/librewolf/librewolf.overrides.cfg"
ZEN_FLATPAK_ID="app.zen_browser.zen"
LIBREWOLF_FLATPAK_ID="io.gitlab.librewolf-community"
ZEN_PROFILE_ROOT="${HOME}/.var/app/${ZEN_FLATPAK_ID}/.zen"
# Flatpak LibreWolf reads librewolf.overrides.cfg only from ~/.librewolf (persisted
# as .var/app/<id>/.librewolf), even for XDG profiles; probed with javascript.enabled.
# Profiles live there too on legacy installs, else in XDG $XDG_CONFIG_HOME/librewolf/librewolf
# (Flatpak XDG_CONFIG_HOME = .var/app/<id>/config).
_lw_app="${HOME}/.var/app/${LIBREWOLF_FLATPAK_ID}"
LIBREWOLF_OVERRIDES_DIR="$_lw_app/.librewolf"
if [[ -f "$_lw_app/.librewolf/profiles.ini" ]]; then
  LIBREWOLF_HOME="$_lw_app/.librewolf"
else
  LIBREWOLF_HOME="$_lw_app/config/librewolf/librewolf"
fi
unset _lw_app
# Chameleon (fingerprint spoofing). Zen and foxcage install it from AMO by
# policy; LibreWolf Flatpak has no writable policy path, so it is sideloaded
# into each profile. Pin only seeds the first copy; AMO auto-update takes over.
# Update: curl -fsS https://addons.mozilla.org/api/v5/addons/addon/chameleon-ext/
#   → current_version.file.{url,hash}; bump "version" in security/browsers/chameleon/chameleon-settings*.json,
#   then `make chameleon-refresh` (re-extracts validator-rules.json and validates both files).
CHAMELEON_GUID="{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}"
CHAMELEON_XPI_URL="${CHAMELEON_XPI_URL:-https://addons.mozilla.org/firefox/downloads/file/5180024/chameleon_ext-0.22.89.1.xpi}"
CHAMELEON_XPI_SHA256="${CHAMELEON_XPI_SHA256:-baf353ab6a07c2624740520a4fa538087a2ba5788b82f19018e3a2589671eaaa}"
# Profile sideloads start disabled (default scopes 15). The pref sits in the profile's
# user.js, verified to enable the sideload in a throwaway profile. Trade-off: any
# AMO-signed XPI dropped into extensions/ starts enabled; whatever can write the
# profile can already rewrite prefs.js. Tagged so uninstall.sh removes only this line.
LIBREWOLF_SIDELOAD_PREF='user_pref("extensions.autoDisableScopes", 14); // browser-hardening.sh: Chameleon sideload'

# Set by deploy_browser_policies when /etc writes need a re-run with sudo.
BROWSER_ETC_DEPLOY_FAILED=0

# Flatpak extension arch (arm64 → aarch64). Shared by deploy + check.
flatpak_ext_arch() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64 | aarch64) printf '%s' "$arch" ;;
    arm64) printf 'aarch64' ;;
    *) printf 'x86_64' ;;
  esac
}

# Zen Flatpak systemconfig extension (mounted at /app/etc/zen).
zen_systemconfig_dir() {
  printf '%s/flatpak/extension/%s.systemconfig/%s/stable' \
    "${XDG_DATA_HOME:-$HOME/.local/share}" "$ZEN_FLATPAK_ID" "$(flatpak_ext_arch)"
}

# sudo: askpass when SUDO_ASKPASS set; else TTY prompt; else -n (no hang).
_browser_sudo() {
  if [[ -n "${SUDO_ASKPASS:-}" ]]; then
    sudo -A "$@"
  elif [[ -t 0 ]]; then
    sudo "$@"
  else
    sudo -n "$@"
  fi
}

read_browser_flatpaks() {
  [[ -f "$BROWSERS_LIST" ]] || return 0
  grep -v '^#' "$BROWSERS_LIST" | grep -v '^[[:space:]]*$' || true
}

deploy_file_policy() {
  local src="$1" dest="$2"
  [[ -f "$src" ]] || {
    echo "WARN: missing policy source: $src" >&2
    return 1
  }
  if ! _browser_sudo mkdir -p "$(dirname "$dest")"; then
    echo "⚠ need sudo for $dest (re-run: bash security/scripts/browser-hardening.sh)" >&2
    return 1
  fi
  if ! _browser_sudo cp "$src" "$dest"; then
    echo "⚠ need sudo to write $dest" >&2
    return 1
  fi
  _browser_sudo chmod 644 "$dest" || true
  echo "✓ deployed $(basename "$dest") → $dest"
}

# Print chromium-base merged with an optional brand overlay (missing → base only).
chromium_policy_json() {
  local extra="$1"
  if [[ ! -f "$CHROMIUM_BASE" ]]; then
    echo "WARN: missing chromium base policy $CHROMIUM_BASE" >&2
    return 1
  fi
  if ! command -v jq >/dev/null 2>&1; then
    echo "WARN: jq not installed — cannot merge chromium policies" >&2
    return 1
  fi
  if [[ -n "$extra" && -f "$extra" ]]; then
    jq -s 'add' "$CHROMIUM_BASE" "$extra"
  else
    jq '.' "$CHROMIUM_BASE"
  fi
}

deploy_chromium_policy() {
  local extra="$1" dest="$2" merged
  merged="$(chromium_policy_json "$extra")" || return 1
  if ! _browser_sudo mkdir -p "$(dirname "$dest")"; then
    echo "⚠ need sudo for $dest (re-run: bash security/scripts/browser-hardening.sh)" >&2
    return 1
  fi
  if ! printf '%s\n' "$merged" | _browser_sudo tee "$dest" >/dev/null; then
    echo "⚠ need sudo to write $dest" >&2
    return 1
  fi
  _browser_sudo chmod 644 "$dest" || true
  echo "✓ deployed $(basename "$dest") → $dest"
}

# Only real profiles (prefs.js present). Skip "Profile Groups" and other dirs.
deploy_zen_userjs() {
  if [[ ! -f "$ZEN_USERJS_SRC" ]]; then
    echo "WARN: missing Zen user.js source: $ZEN_USERJS_SRC" >&2
    return 0
  fi
  if [[ ! -d "$ZEN_PROFILE_ROOT" ]]; then
    echo "⚠ Zen not run yet — launch Zen once, then re-run: bash security/scripts/browser-hardening.sh"
    return 0
  fi
  local deployed=0 prof
  for prof in "$ZEN_PROFILE_ROOT"/*; do
    [[ -d "$prof" ]] || continue
    if [[ -f "$prof/user.js" && ! -f "$prof/prefs.js" ]]; then
      rm -f "$prof/user.js"
      echo "✓ removed stray Zen user.js → $prof/user.js"
    fi
  done
  for prof in "$ZEN_PROFILE_ROOT"/*; do
    [[ -d "$prof" ]] || continue
    [[ -f "$prof/prefs.js" ]] || continue
    cp "$ZEN_USERJS_SRC" "$prof/user.js"
    chmod 644 "$prof/user.js"
    echo "✓ deployed Zen user.js → $prof/user.js"
    deployed=1
  done
  if [[ $deployed -eq 0 ]]; then
    echo "⚠ No Zen profile dirs with prefs.js under $ZEN_PROFILE_ROOT — launch Zen once, then re-run"
  fi
}

# Install the mods in mods.txt into each Zen profile, the way Zen's own store does:
# entry in zen-themes.json + chrome/zen-themes/<id>/{chrome.css,readme.md,preferences.json}.
# Mods already listed (installed, or disabled by the user) are left alone.
# Refuses CSS that loads remote resources (url(http…), @import).
deploy_zen_mods() {
  [[ -f "$ZEN_MODS_LIST" && -d "$ZEN_PROFILE_ROOT" ]] || return 0
  command -v jq >/dev/null 2>&1 || {
    echo "WARN: jq not installed — Zen mods skipped" >&2
    return 0
  }
  local rc=0 prof db id meta dir f url
  for prof in "$ZEN_PROFILE_ROOT"/*/; do
    [[ -f "${prof}prefs.js" ]] || continue
    db="${prof}zen-themes.json"
    [[ -s "$db" ]] || echo '{}' >"$db"
    if ! jq -e 'type == "object"' "$db" >/dev/null 2>&1; then
      echo "⚠ $db is not a JSON object — Zen mods skipped for this profile" >&2
      rc=1
      continue
    fi
    while read -r id _; do
      [[ $id =~ ^[0-9a-f-]{36}$ ]] || continue
      jq -e --arg id "$id" 'has($id)' "$db" >/dev/null && continue
      if ! meta="$(curl -fsSL --proto '=https' --tlsv1.2 "$ZEN_MODS_STORE/$id/theme.json")" \
        || [[ "$(jq -r .id <<<"$meta")" != "$id" ]]; then
        echo "⚠ Zen mod $id: store lookup failed (re-run later)" >&2
        rc=1
        continue
      fi
      dir="${prof}chrome/zen-themes/$id"
      mkdir -p "$dir"
      for f in style:chrome.css readme:readme.md preferences:preferences.json; do
        url="$(jq -r --arg k "${f%%:*}" '.[$k] // empty' <<<"$meta")"
        [[ -n $url ]] || continue
        # Only the official store repo; anything else is refused.
        if [[ $url != "$ZEN_MODS_RAW/$id/"* ]] \
          || ! curl -fsSL --proto '=https' --tlsv1.2 -o "$dir/${f#*:}" "$url"; then
          echo "⚠ Zen mod $id: cannot fetch ${f#*:} from $url" >&2
          rm -rf "$dir"
          rc=1
          continue 2
        fi
      done
      if grep -qiE "$ZEN_MODS_REMOTE_RE" "$dir/chrome.css"; then
        echo "⚠ Zen mod $id: CSS loads remote resources — refused" >&2
        rm -rf "$dir"
        rc=1
        continue
      fi
      jq --arg id "$id" --argjson m "$meta" '.[$id] = ($m + {enabled: true})' "$db" >"$db.tmp" \
        && mv "$db.tmp" "$db"
      echo "✓ Zen mod $(jq -r .name <<<"$meta") → $dir"
    done < <(grep -v '^[[:space:]]*#' "$ZEN_MODS_LIST")
    zen_mods_apply "$prof" || rc=1
  done
  return "$rc"
}

# Pref defaults of the enabled mods that prefs.js lacks, one `name", value` line each
# (ZenMods #setDefaults: checkbox → bool, else defaultValue.toString(); null skipped).
# Shared by zen_mods_apply and check.sh. Non-zero if a preferences.json is unreadable.
zen_mods_missing_defaults() {
  local prof=$1 db="$1zen-themes.json" prefs id defaults line rc=0
  for prefs in "${prof}"chrome/zen-themes/*/preferences.json; do
    [[ -f $prefs ]] || continue
    id="$(basename "$(dirname "$prefs")")"
    jq -e --arg id "$id" '.[$id] | (has("enabled") | not) or .enabled' "$db" >/dev/null 2>&1 || continue
    if ! defaults="$(jq -r '.[] | (.defaultValue | type) as $t
        | select(.property != null and ($t == "boolean" or $t == "string" or $t == "number"))
        | "\(.property)\", " + (if .type == "checkbox" then (.defaultValue | tojson)
                               else (.defaultValue | tostring | tojson) end)' "$prefs")"; then
      echo "⚠ Zen mod $id: unreadable preferences.json — defaults skipped" >&2
      rc=1
      continue
    fi
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      grep -qF "user_pref(\"${line%%\"*}\"" "${prof}prefs.js" 2>/dev/null || printf '%s\n' "$line"
    done <<<"$defaults"
  done
  return "$rc"
}

# Zen rebuilds chrome/zen-themes.css (loaded at startup) and sets mod pref defaults
# only when mods change from its own UI, never at startup. Mirror ZenMods'
# #writeStylesheet / #setDefaults for every enabled mod in zen-themes.json.
zen_mods_apply() {
  local prof=$1 db="$1zen-themes.json" css="$1chrome/zen-themes.css" id missing line rc=0
  if ! mkdir -p "${prof}chrome" || ! {
    printf '/* Zen Mods - Generated by ZenMods.\n* FILE GENERATED AT: %s\n' "$(date)"
    printf '* DO NOT EDIT THIS FILE DIRECTLY!\n* Your changes will be overwritten.\n'
    printf '* Instead, go to the preferences and edit the mods there.\n*/\n'
    while read -r id; do
      [[ -f "${prof}chrome/zen-themes/$id/chrome.css" ]] || continue
      jq -r --arg id "$id" '.[$id] | "\n/* Name: \(.name) */\n/* Description: \(.description) */\n/* Author: @\(.author) */"' "$db"
      cat "${prof}chrome/zen-themes/$id/chrome.css"
    done < <(jq -r 'to_entries[] | select((.value | has("enabled") | not) or .value.enabled) | .key' "$db")
    printf '\n/* End of Zen Mods */\n'
  } >"$css.tmp" || ! mv "$css.tmp" "$css"; then
    rm -f "$css.tmp"
    echo "⚠ cannot write $css — Zen mods stay inactive" >&2
    return 1
  fi

  missing="$(zen_mods_missing_defaults "$prof")" || rc=1
  [[ -n $missing ]] || return "$rc"
  # prefs.js is rewritten by Zen on exit: only while Zen is closed. (Not the profile's
  # lock symlink: it outlives Zen and holds a sandbox PID.) check.sh reports leftovers.
  if flatpak ps --columns=application 2>/dev/null | grep -qx "$ZEN_FLATPAK_ID"; then
    echo "⚠ Zen is running — mod defaults not set; close Zen and re-run browser-hardening.sh" >&2
    return "$rc"
  fi
  while IFS= read -r line; do
    printf 'user_pref("%s);\n' "$line" >>"${prof}prefs.js"
  done <<<"$missing"
  return "$rc"
}

# Flatpak Zen does not see /etc/firefox; use systemconfig extension.
deploy_zen_flatpak_policies() {
  [[ -f "$ZEN_POLICY_SRC" ]] || return 0
  if ! command -v flatpak >/dev/null 2>&1; then
    return 0
  fi
  if ! flatpak info "$ZEN_FLATPAK_ID" &>/dev/null; then
    return 0
  fi
  local dest_dir dest
  dest_dir="$(zen_systemconfig_dir)/policies"
  dest="${dest_dir}/policies.json"
  mkdir -p "$dest_dir"
  cp "$ZEN_POLICY_SRC" "$dest"
  chmod 644 "$dest"
  echo "✓ deployed Zen Flatpak policies → $dest"
}

deploy_librewolf_overrides() {
  if [[ ! -f "$LIBREWOLF_OVERRIDES_SRC" ]]; then
    echo "WARN: missing LibreWolf overrides: $LIBREWOLF_OVERRIDES_SRC" >&2
    return 0
  fi
  if ! command -v flatpak >/dev/null 2>&1 \
    || ! flatpak info "$LIBREWOLF_FLATPAK_ID" &>/dev/null; then
    return 0
  fi
  mkdir -p "$LIBREWOLF_OVERRIDES_DIR"
  cp "$LIBREWOLF_OVERRIDES_SRC" "$LIBREWOLF_OVERRIDES_DIR/librewolf.overrides.cfg"
  chmod 644 "$LIBREWOLF_OVERRIDES_DIR/librewolf.overrides.cfg"
  echo "✓ deployed LibreWolf overrides → $LIBREWOLF_OVERRIDES_DIR/librewolf.overrides.cfg"
}

# Sideload Chameleon into LibreWolf profiles that lack it and add the user.js pref
# that enables it. Never overwrites an XPI: it may be a newer auto-updated copy.
deploy_librewolf_chameleon() {
  if ! command -v flatpak >/dev/null 2>&1 \
    || ! flatpak info "$LIBREWOLF_FLATPAK_ID" &>/dev/null; then
    return 0
  fi
  local profs=() prof tmp got
  for prof in "$LIBREWOLF_HOME"/*/; do
    [[ -f "${prof}prefs.js" ]] || continue
    if ! grep -qxF "$LIBREWOLF_SIDELOAD_PREF" "${prof}user.js" 2>/dev/null; then
      printf '%s\n' "$LIBREWOLF_SIDELOAD_PREF" >>"${prof}user.js"
      echo "✓ LibreWolf user.js enables profile sideloads → ${prof}user.js"
    fi
    [[ -f "${prof}extensions/${CHAMELEON_GUID}.xpi" ]] || profs+=("${prof%/}")
  done
  if ((${#profs[@]} == 0)); then
    [[ -n "$(compgen -G "$LIBREWOLF_HOME/*/prefs.js")" ]] \
      || echo "⚠ LibreWolf not run yet — launch it once, then re-run: bash security/scripts/browser-hardening.sh"
    return 0
  fi
  tmp="$(mktemp)"
  if ! curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp" "$CHAMELEON_XPI_URL"; then
    rm -f "$tmp"
    echo "⚠ Chameleon download failed — LibreWolf left without it (re-run later)" >&2
    return 0
  fi
  got="$(sha256sum "$tmp" | awk '{print $1}')"
  if [[ $got != "$CHAMELEON_XPI_SHA256" ]]; then
    rm -f "$tmp"
    echo "⚠ Chameleon XPI SHA-256 mismatch (got $got) — not installed" >&2
    return 1
  fi
  for prof in "${profs[@]}"; do
    install -D -m 644 "$tmp" "$prof/extensions/${CHAMELEON_GUID}.xpi"
    echo "✓ sideloaded Chameleon → $prof/extensions/${CHAMELEON_GUID}.xpi"
  done
  rm -f "$tmp"
}

# Older deploys added --filesystem=/etc/brave/policies:ro to Brave's user override. Flatpak
# refuses it ("/etc" is reserved) and warns on every launch; the launcher already links
# /run/host/etc/brave/policies via host-etc. Reset the override only if it holds nothing else.
remove_stale_brave_override() {
  command -v flatpak >/dev/null 2>&1 || return 0
  local cur
  cur="$(flatpak override --user --show com.brave.Browser 2>/dev/null)" || return 0
  if [[ "$(grep -v '^[[:space:]]*$' <<<"$cur")" == $'[Context]\nfilesystems=/etc/brave/policies:ro;' ]]; then
    flatpak override --user --reset com.brave.Browser \
      && echo "✓ removed stale Brave Flatpak override /etc/brave/policies:ro"
  fi
}

deploy_browser_policies() {
  BROWSER_ETC_DEPLOY_FAILED=0
  local user_rc=0

  # User-writable first so non-interactive / no-sudo still hardens Flatpak browsers.
  deploy_zen_flatpak_policies
  deploy_zen_userjs
  deploy_zen_mods || user_rc=1
  deploy_librewolf_overrides
  deploy_librewolf_chameleon || user_rc=1
  remove_stale_brave_override

  # /etc needs sudo — failures must not skip the layers above.
  if ! deploy_chromium_policy "$CHROME_EXTRA" /etc/opt/chrome/policies/managed/00-privacy.json; then
    BROWSER_ETC_DEPLOY_FAILED=1
  fi
  if ! deploy_chromium_policy "$BRAVE_EXTRA" /etc/brave/policies/managed/00-privacy.json; then
    BROWSER_ETC_DEPLOY_FAILED=1
  fi
  if ! deploy_file_policy "$ZEN_POLICY_SRC" /etc/firefox/policies/policies.json; then
    BROWSER_ETC_DEPLOY_FAILED=1
  fi

  if [[ "$BROWSER_ETC_DEPLOY_FAILED" -ne 0 ]]; then
    echo "⚠ /etc browser policies not fully updated — run in a terminal: bash security/scripts/browser-hardening.sh" >&2
    return 1
  fi
  return "$user_rc"
}

verify_browser_flatpaks() {
  command -v flatpak >/dev/null 2>&1 || {
    echo "⚠ flatpak not installed"
    return 0
  }
  local app
  while IFS= read -r app; do
    [[ -n "$app" ]] || continue
    if flatpak info "$app" &>/dev/null; then
      echo "✓ flatpak installed: $app"
    else
      echo "⚠ flatpak missing: $app (run provision/scripts/install-flatpaks.sh)"
    fi
  done < <(read_browser_flatpaks)
}
