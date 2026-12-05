#!/usr/bin/env bash
# terminals-check.sh — verify the shared terminal baseline and each config parses.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0

fail() {
  echo "✗ $*"
  FAIL=1
}
ok() { echo "✓ $*"; }

if ! python3 - "$ROOT" <<'PY'
import sys
import tomllib
from pathlib import Path

root = Path(sys.argv[1])
errors = 0


def check(cond: bool, label: str) -> None:
    global errors
    print(("✓ " if cond else "✗ ") + label)
    if not cond:
        errors += 1


def text(rel: str) -> str:
    return (root / rel).read_text()


kitty = text("stow/kitty/.config/kitty/kitty.conf")
check("initial_window_width   120c" in kitty and "initial_window_height  34c" in kitty,
      "kitty 120x34")
check("clipboard_control      write-clipboard" in kitty, "kitty clipboard write-only")
check("map kitty_mod+f search_scrollback" in kitty, "kitty Ctrl+Shift+F search_scrollback")

ghostty = text("stow/ghostty/.config/ghostty/config")
check("window-width = 120" in ghostty and "window-height = 34" in ghostty, "ghostty 120x34")
check("clipboard-read = ask" in ghostty, "ghostty clipboard read asks")
check("keybind = ctrl+shift+f11=toggle_fullscreen" in ghostty, "ghostty fullscreen")

alacritty = tomllib.loads(text("stow/alacritty/.config/alacritty/alacritty.toml"))
check(alacritty["window"]["dimensions"] == {"columns": 120, "lines": 34}, "alacritty 120x34")
check(alacritty["terminal"]["osc52"] == "OnlyCopy", "alacritty OSC 52 copy-only")
actions = {b.get("action") for b in alacritty["keyboard"]["bindings"]}
for action in ("SearchForward", "SearchBackward", "ClearHistory", "ToggleFullscreen"):
    check(action in actions, f"alacritty {action}")

contour = text("stow/contour/.config/contour/contour.yml")
for needle, label in [
    ("            size: 17", "contour font 17 px"),
    ("        terminal_size:", "contour terminal size"),
    ("            columns: 120", "contour width 120"),
    ("            lines: 34", "contour height 34"),
    ("            limit: 50000", "contour 50k history"),
    ("tab_bar_position: Bottom", "contour bottom tabs"),
    ("gui_config_locked: true", "contour GUI config locked"),
    ("live_config: true", "contour live reload"),
]:
    check(needle in contour, label)

try:
    import yaml
except ImportError:
    print("○ contour YAML structure skipped (PyYAML missing)")
else:
    data = yaml.safe_load(contour)
    profile = data["profiles"]["main"]
    check(profile["font"]["size"] == 17 and profile["history"]["limit"] == 50000,
          "contour YAML parses with parity values")
    check(data["tab_bar_position"] == "Bottom" and data["live_config"] is True,
          "contour YAML tab/reload policy")

kgx = text("desktop/scripts/gnome-console-setup.sh")
check("dconf write /org/gnome/Console/scrollback-lines 50000" in kgx,
      "GNOME Console 50k history")

raise SystemExit(1 if errors else 0)
PY
then
  FAIL=1
fi

if command -v ghostty >/dev/null 2>&1; then
  if ghostty +validate-config --config-file="$ROOT/stow/ghostty/.config/ghostty/config"; then
    ok "ghostty validate-config"
  else
    fail "ghostty validate-config"
  fi
else
  echo "○ ghostty not installed (static checks only)"
fi

((FAIL == 0)) && ok "terminal baseline is consistent"
exit "$FAIL"
