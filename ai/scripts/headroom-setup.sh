#!/usr/bin/env bash
# headroom-setup.sh — install Headroom + MCP for Claude; print Cursor proxy steps

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PORT="${HEADROOM_PORT:-8787}"
# shellcheck source=../lib/pipx.sh
source "$REPO_ROOT/ai/lib/pipx.sh"
export PATH="${HOME}/.opencode/bin:${HOME}/.npm-global/bin:${HOME}/.local/bin:${PATH}"

bash "$REPO_ROOT/ai/scripts/install-headroom.sh"
pipx_path_prepend

echo ""
echo "Registering Headroom MCP server and proxy env for detected agents..."
headroom mcp install --force --proxy-url "http://127.0.0.1:${PORT}" \
  || {
    echo "error: headroom MCP registration failed" >&2
    exit 1
  }

HEADROOM_BIN="$(command -v headroom || echo "${HOME}/.local/bin/headroom")"
python3 - "$HEADROOM_BIN" "$PORT" <<'PY'
import json, sys
from pathlib import Path

headroom_bin, port = sys.argv[1], sys.argv[2]
home = Path.home()

# 1. Merge ANTHROPIC_BASE_URL + ENABLE_TOOL_SEARCH into ~/.claude/settings.json
claude_settings = home / ".claude/settings.json"
if claude_settings.parent.is_dir():
    data = {}
    if claude_settings.is_file():
        try:
            data = json.loads(claude_settings.read_text())
        except json.JSONDecodeError:
            data = None
    if isinstance(data, dict):
        env = data.setdefault("env", {})
        if isinstance(env, dict):
            env["ANTHROPIC_BASE_URL"] = f"http://127.0.0.1:{port}"
            env["ENABLE_TOOL_SEARCH"] = "true"
            claude_settings.write_text(json.dumps(data, indent=2) + "\n")
            print(f"updated {claude_settings} env (ANTHROPIC_BASE_URL)")

PY

python3 "$REPO_ROOT/ai/lib/mcp_merge.py" \
  --name headroom --command "$HEADROOM_BIN" --arg mcp --arg serve --no-claude

cat <<EOF

Headroom is ready.

Always-on proxy (recommended):
  headroom install apply --preset persistent-service --runtime python --scope user \\
    --providers auto --profile default --port ${PORT} --backend anthropic --mode token --no-telemetry
  systemctl --user status headroom-default.service
  headroom doctor

Claude Code (one command — proxy + launch):
  hr-claude
  # or: headroom wrap claude

Cursor (paste Base URL into Settings → Models; IDE ignores shell env):
  hr-cursor
  # Override OpenAI Base URL with the URL printed by hr-cursor

OpenCode / Antigravity CLI:
  hr-opencode
  hr-agy

One-shot proxy only:
  hr-proxy
  # or: ANTHROPIC_BASE_URL=http://127.0.0.1:${PORT} claude
  # persistent: systemctl --user enable --now hr-proxy.service

MCP (Claude / Cursor / Antigravity / OpenCode / Gemini when detected):
  headroom mcp install --force

If doctor warns Base URL env is unset in this shell:
  source ~/.zshrc   # or open a new terminal

Note: Headroom 0.34+ no longer bundles RTK. Keep RTK separately
(rtk-ai/rtk) under e.g. ~/.local/share/rtk (not ~/.headroom/bin) so
headroom wrap/init does not purge it. Telemetry stays off.

EOF
