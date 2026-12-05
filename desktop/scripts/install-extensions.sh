#!/usr/bin/env bash
# install-extensions.sh — fetch missing zips (optional) then enable desktop/gnome/extensions.txt.
# Exits nonzero when a listed extension is not installed; one that is installed
# but unknown to the running Shell (unpacked this session) is a re-login warning.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
EXT_FILE="$REPO_ROOT/desktop/gnome/extensions.txt"
# Set GNOME_EXT_FETCH=1 to download/build zips first (session setup does this).
FETCH="${GNOME_EXT_FETCH:-0}"

if ! command -v gnome-extensions >/dev/null 2>&1; then
  echo "gnome-extensions not found — install gnome-shell-extensions and run from a GNOME session." >&2
  exit 1
fi

if [[ ! -f "$EXT_FILE" ]]; then
  echo "Extension list not found: $EXT_FILE"
  exit 1
fi

if [[ "$FETCH" == "1" && -f "$REPO_ROOT/desktop/scripts/fetch-gnome-extensions.sh" ]]; then
  bash "$REPO_ROOT/desktop/scripts/fetch-gnome-extensions.sh"
fi

echo "Enabling GNOME extensions..."

failed=0
needs_relogin=0
while read -r extension; do
  [[ -z "$extension" || "$extension" =~ ^# ]] && continue
  echo "  $extension"
  if ! gnome-extensions enable "$extension" 2>/dev/null; then
    # The running Shell only knows extensions present at startup; one unpacked
    # in this session is installed but needs a re-login, not a failure.
    if [[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$extension" ||
      -d "/usr/share/gnome-shell/extensions/$extension" ||
      -d "/usr/local/share/gnome-shell/extensions/$extension" ]]; then
      echo "    ⚠ installed but not loaded in this session (log out/in): $extension" >&2
      needs_relogin=1
    else
      echo "    ✗ not installed: $extension" >&2
      failed=1
    fi
  fi
done <"$EXT_FILE"

# Drop stale UUIDs that break enabled-extensions (guarded for headless/empty output).
python3 - <<'PY'
import ast
import subprocess

try:
    raw = subprocess.check_output(
        ["gsettings", "get", "org.gnome.shell", "enabled-extensions"], text=True
    ).strip()
except subprocess.CalledProcessError:
    raise SystemExit(0)
s = raw.split(" ", 1)[-1] if raw.startswith("@as") else raw
try:
    lst = ast.literal_eval(s)
except (SyntaxError, ValueError, MemoryError, TypeError):
    raise SystemExit(0)
if not isinstance(lst, list) or "clipd@devtochukwu" not in lst:
    raise SystemExit(0)
lst = [x for x in lst if x != "clipd@devtochukwu"]
gv = "[" + ", ".join(repr(x) for x in lst) + "]"
subprocess.check_call(["gsettings", "set", "org.gnome.shell", "enabled-extensions", gv])
PY

if ((failed)); then
  echo "✗ some extensions are not installed (see above)" >&2
  exit 1
fi
if ((needs_relogin)); then
  echo "○ reload the GNOME session (log out/in), then re-run this script" >&2
fi
echo "✓ Extension enable pass complete."
echo "  Wayland: log out → log in to clear OUT OF DATE and load metadata patches."
