#!/usr/bin/env bats
# ai/lib/mcp_merge.py: one MCP config merger for Obscura, BLA, REA and Headroom.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  H="$BATS_TEST_TMPDIR/home"
  mkdir -p "$H/.claude" "$H/.cursor" "$H/.gemini/config" "$H/.config/opencode"
  printf '{"projects":{"p":{"mcpServers":{"tool":{"command":"old"}}}}}' >"$H/.claude.json"
  printf '{"mcpServers":{}}' >"$H/.cursor/mcp.json"
  printf '{"theme":"dark"}' >"$H/.gemini/settings.json"
  printf '{"mcpServers":{}}' >"$H/.gemini/config/mcp_config.json"
  printf '{"$schema":"https://opencode.ai/config.json","mcp":{}}' >"$H/.config/opencode/opencode.json"
}

merge() {
  run env HOME="$H" python3 "$ROOT/ai/lib/mcp_merge.py" "$@"
  [ "$status" -eq 0 ]
}

@test "merge writes every client shape and clears stale Claude projects entries" {
  merge --name tool --command /bin/tool --arg mcp --opencode "$H/.config/opencode" || return 1
  python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
h = Path(sys.argv[1])
claude = json.loads((h / ".claude.json").read_text())
assert claude["mcpServers"]["tool"] == {
    "command": "/bin/tool", "args": ["mcp"], "type": "stdio", "env": {}
}, claude["mcpServers"]["tool"]
assert "tool" not in claude["projects"]["p"]["mcpServers"]
for path in (".cursor/mcp.json", ".gemini/settings.json", ".gemini/config/mcp_config.json"):
    assert json.loads((h / path).read_text())["mcpServers"]["tool"] == {
        "command": "/bin/tool", "args": ["mcp"]
    }, path
assert json.loads((h / ".config/opencode/opencode.json").read_text())["mcp"]["tool"] == {
    "type": "local", "command": ["/bin/tool", "mcp"], "enabled": True
}
PY
}

@test "update-existing refreshes only matching env and keeps command/args" {
  python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1]) / ".cursor/mcp.json"
p.write_text(json.dumps({"mcpServers": {
    "tool": {"command": "npx", "args": ["-y", "rea-agents@7.0.0", "mcp"], "env": {"OLD": "1"}},
    "other": {"command": "npx", "args": ["-y", "other", "mcp"]},
}}))
PY
  merge --name tool --update-existing --env-only --require-substr rea-agents \
    --command npx --arg=-y --arg rea-agents@7.0.0 --arg mcp --env JAVA_HOME=/jdk || return 1
  python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
data = json.loads((Path(sys.argv[1]) / ".cursor/mcp.json").read_text())["mcpServers"]
assert data["tool"]["command"] == "npx"
assert data["tool"]["args"] == ["-y", "rea-agents@7.0.0", "mcp"]
assert data["tool"]["env"] == {"OLD": "1", "JAVA_HOME": "/jdk"}
assert "env" not in data["other"]
PY
}

@test "update-existing leaves non-matching entries alone" {
  merge --name tool --update-existing --env-only --require-substr absent \
    --command npx --arg mcp --env K=V --path "$H/.cursor/mcp.json" || return 1
  run python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
data = json.loads((Path(sys.argv[1]) / ".cursor/mcp.json").read_text())
assert data["mcpServers"] == {}
PY
  [ "$status" -eq 0 ]
}

@test "bad OpenCode JSON fails instead of being skipped" {
  printf '{bad' >"$H/.config/opencode/opencode.json"
  run env HOME="$H" python3 "$ROOT/ai/lib/mcp_merge.py" \
    --name tool --command /bin/tool --arg mcp --opencode "$H/.config/opencode"
  [ "$status" -ne 0 ]
  [[ $output == *"bad json"* ]]
}

@test "preserve-entry keeps fields rea setup added" {
  mkdir -p "$H/.config/VSCodium/User"
  printf '{"mcpServers":{"rea":{"command":"npx","args":["old"],"type":"stdio","env":{"KEEP":"1"}}}}' \
    >"$H/.config/VSCodium/User/mcp.json"
  merge --name rea --command npx --arg=-y --arg rea-agents@7.0.0 --arg mcp \
    --path "$H/.config/VSCodium/User/mcp.json" --create --preserve-entry \
    --env JAVA_HOME=/jdk || return 1
  python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
entry = json.loads((Path(sys.argv[1]) / ".config/VSCodium/User/mcp.json").read_text())["mcpServers"]["rea"]
assert entry["type"] == "stdio"
assert entry["env"] == {"KEEP": "1", "JAVA_HOME": "/jdk"}, entry["env"]
assert entry["command"] == "npx"
assert entry["args"] == ["-y", "rea-agents@7.0.0", "mcp"]
PY
}

@test "explicit --path --create writes a missing config" {
  merge --name tool --command /bin/tool --arg mcp \
    --path "$H/.config/VSCodium/User/mcp.json" --create || return 1
  run python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1]) / ".config/VSCodium/User/mcp.json"
assert json.loads(p.read_text())["mcpServers"]["tool"] == {
    "command": "/bin/tool", "args": ["mcp"]
}
PY
  [ "$status" -eq 0 ]
}
