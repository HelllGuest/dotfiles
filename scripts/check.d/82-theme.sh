# 82-theme.sh — sourced by scripts/check.sh at top level, in name order:
# shares check_fail/CHECK_FAILED, MODE and REPO_ROOT with the other checks.
# shellcheck shell=bash
# Stock Adwaita or an installed theme pack via theme-setup.sh --check; no
# leftover GDM theme hook or orphaned login-screen patch.

_theme_rc=0
_theme_out="$(bash "$REPO_ROOT/desktop/scripts/theme-setup.sh" --check 2>&1)" || _theme_rc=$?
case $_theme_rc in
  0) echo "✓ desktop theme: ${_theme_out:-stock Adwaita}" ;;
  1) check_fail "theme: ${_theme_out:-check failed} — bash desktop/scripts/theme-setup.sh" ;;
  *) echo "○ theme: ${_theme_out:-rc $_theme_rc}" ;;
esac
unset _theme_rc _theme_out
