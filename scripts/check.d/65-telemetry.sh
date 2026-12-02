# 65-telemetry.sh — sourced by scripts/check.sh at top level, in name order:
# shares check_fail/CHECK_FAILED, MODE and REPO_ROOT with the other checks.
# shellcheck shell=bash
# Telemetry opt-outs (env, GNOME, editors, AI tools).

echo "--- Telemetry / privacy ---"
TELEMETRY_ENV_D="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d/90-telemetry-optout.conf"
if [[ -f "$TELEMETRY_ENV_D" ]]; then
    echo "✓ $TELEMETRY_ENV_D"
    for key in DO_NOT_TRACK DISABLE_TELEMETRY OTEL_SDK_DISABLED HEADROOM_TELEMETRY GOTELEMETRY NEXT_TELEMETRY_DISABLED; do
        if grep -q "^${key}=" "$TELEMETRY_ENV_D"; then
            echo "✓ env $key"
        else
            check_fail "env $key missing in telemetry-optout.conf"
        fi
    done
else
    check_fail "telemetry-optout.conf missing (stow privacy / bash security/scripts/privacy-hardener.sh)"
fi
if command -v gsettings >/dev/null 2>&1; then
    if [[ "$(gsettings get org.gnome.desktop.privacy report-technical-problems 2>/dev/null)" == "false" ]]; then
        echo "✓ GNOME report-technical-problems=false"
    else
        check_fail "GNOME report-technical-problems not false (bash security/scripts/privacy-hardener.sh)"
    fi
fi
if [[ -f "${HOME}/.dart-tool/dart-flutter-telemetry.config" ]] \
  && grep -q '^reporting=0' "${HOME}/.dart-tool/dart-flutter-telemetry.config"; then
    echo "✓ Flutter/Dart reporting=0"
else
    echo "○ Flutter telemetry config missing (optional: bash security/scripts/privacy-hardener.sh)"
fi
if [[ -f "${HOME}/.claude/settings.json" ]] \
  && grep -q 'DISABLE_TELEMETRY' "${HOME}/.claude/settings.json"; then
    echo "✓ Claude settings DISABLE_TELEMETRY"
else
    echo "○ Claude settings telemetry flags missing (ai-rules install / privacy-hardener)"
fi
cursor_settings="${XDG_CONFIG_HOME:-$HOME/.config}/Cursor/User/settings.json"
if [[ -f "$cursor_settings" ]] \
  && grep -q '"telemetry.telemetryLevel": "off"' "$cursor_settings"; then
    echo "✓ Cursor telemetry.telemetryLevel=off"
else
    echo "○ Cursor telemetry off not confirmed"
fi
if [[ -f "$cursor_settings" ]] \
  && grep -q '"cursor.general.privacyMode": "enabled"' "$cursor_settings"; then
    echo "✓ Cursor privacyMode=enabled"
else
    echo "○ Cursor privacyMode not confirmed"
fi
# cursor.general.* belong only on Cursor; leftover keys on other IDEs are a bug.
for _non_cursor in \
  "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json" \
  "${XDG_CONFIG_HOME:-$HOME/.config}/VSCodium/User/settings.json" \
  "${XDG_CONFIG_HOME:-$HOME/.config}/Antigravity IDE/User/settings.json" \
  "${XDG_CONFIG_HOME:-$HOME/.config}/Antigravity/User/settings.json"
do
  if [[ -f "$_non_cursor" ]] && grep -q 'cursor\.general' "$_non_cursor"; then
    check_fail "cursor.general.* in non-Cursor settings: $_non_cursor (re-run privacy-hardener)"
  fi
done
unset _non_cursor
_agy_checked=0
for _agy_settings in \
  "${XDG_CONFIG_HOME:-$HOME/.config}/Antigravity IDE/User/settings.json" \
  "${XDG_CONFIG_HOME:-$HOME/.config}/Antigravity/User/settings.json"
do
  if [[ -f "$_agy_settings" ]]; then
    _agy_checked=1
    if { command -v jq >/dev/null 2>&1 && jq -e '."telemetry.telemetryLevel" == "off"' "$_agy_settings" >/dev/null 2>&1; } \
      || { ! command -v jq >/dev/null 2>&1 && grep -q '"telemetry.telemetryLevel": "off"' "$_agy_settings"; }; then
      echo "✓ Antigravity telemetry.telemetryLevel=off ($_agy_settings)"
    else
      echo "○ Antigravity telemetry off not confirmed ($_agy_settings)"
    fi
  fi
done
if (( ! _agy_checked )); then
  echo "○ Antigravity telemetry off not confirmed"
fi
unset _agy_settings _agy_checked
if [[ -f "${HOME}/.gemini/settings.json" ]] \
  && { { command -v jq >/dev/null 2>&1 \
      && jq -e '.privacy.usageStatisticsEnabled == false and .telemetry.enabled == false' "${HOME}/.gemini/settings.json" >/dev/null 2>&1; } \
    || { ! command -v jq >/dev/null 2>&1 \
      && grep -q '"usageStatisticsEnabled": false' "${HOME}/.gemini/settings.json" \
      && grep -q '"enabled": false' "${HOME}/.gemini/settings.json"; }; }; then
    echo "✓ Gemini usageStatisticsEnabled=false + telemetry.enabled=false"
else
    echo "○ Gemini telemetry opt-out not confirmed"
fi
opencode_settings="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json"
if [[ -f "$opencode_settings" ]] \
  && { { command -v jq >/dev/null 2>&1 \
      && jq -e '.share == "disabled" and .autoupdate == false and .experimental.openTelemetry == false' "$opencode_settings" >/dev/null 2>&1; } \
    || { ! command -v jq >/dev/null 2>&1 \
      && grep -q '"share": "disabled"' "$opencode_settings" \
      && grep -q '"autoupdate": false' "$opencode_settings" \
      && grep -q '"openTelemetry": false' "$opencode_settings"; }; }; then
    echo "✓ OpenCode share=disabled autoupdate=false openTelemetry=false"
else
    echo "○ OpenCode telemetry opt-outs not confirmed"
fi
for _ai_kv in \
  "GEMINI_TELEMETRY_ENABLED=false" \
  "OPENCODE_DISABLE_AUTOUPDATE=1" \
  "DISABLE_NON_ESSENTIAL_MODEL_CALLS=1"
do
    if [[ -f "$TELEMETRY_ENV_D" ]] && grep -qxF "$_ai_kv" "$TELEMETRY_ENV_D"; then
        echo "✓ env ${_ai_kv}"
    else
        echo "○ env ${_ai_kv} missing"
    fi
done
unset _ai_kv
if [[ -f "${HOME}/.claude/settings.json" ]] \
  && grep -q '"skipWebFetchPreflight": true' "${HOME}/.claude/settings.json"; then
    echo "✓ Claude skipWebFetchPreflight=true"
else
    echo "○ Claude skipWebFetchPreflight not confirmed"
fi
