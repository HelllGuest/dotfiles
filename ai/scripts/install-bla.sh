#!/usr/bin/env bash
# install-bla.sh — BLA (bla-agents) Counter-REA blue-defense CLI + MCP
# https://github.com/qybaihe/bla
#
# Installs the pinned npm tarball (SHA-256 verified) and registers the installed
# binary (`bla mcp`) with detected Claude, Cursor, Gemini and OpenCode. The
# `blind-llm-agents` skill is copied from the verified package. This script does
# not run `bla setup`: that registers `npx` (not the checked copy) and writes to
# every detected client, including Codex, plus `.bla-backup` files.
#
# Defensive use only: run BLA on software you own or are authorized to modify.
#
# Env:
#   BLA_VERSION          default 3.7.0
#   BLA_TARBALL_SHA256   expected digest (required when BLA_VERSION != 3.7.0)
#   BLA_RELEASE_DATE     npm --before cutoff for transitive deps
#                        (default 2026-11-30 for 3.7.0)
#   SKIP_MCP=1           install the CLI only; skip agent registration
#   SKIP_SKILL_SYNC=1    skip the agent skill hub sync after registration
#
# Usage:
#   bash ai/scripts/install-bla.sh
#   SKIP_MCP=1 bash ai/scripts/install-bla.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/npm.sh
source "$REPO_ROOT/ai/lib/npm.sh"

BLA_VERSION="${BLA_VERSION:-3.7.0}"
BLA_TARBALL_SHA256="${BLA_TARBALL_SHA256:-}"
if [[ -z "$BLA_TARBALL_SHA256" ]]; then
  [[ "$BLA_VERSION" == "3.7.0" ]] \
    || {
      echo "error: BLA_TARBALL_SHA256 required when BLA_VERSION != 3.7.0" >&2
      exit 1
    }
  BLA_TARBALL_SHA256=f555a7030ed124f610e9d370d0a9499686cece15db75a6cc325a1f3b893c8d49
fi
BLA_TARBALL_URL="https://registry.npmjs.org/bla-agents/-/bla-agents-${BLA_VERSION}.tgz"
BLA_RELEASE_DATE="${BLA_RELEASE_DATE:-}"
if [[ -z "$BLA_RELEASE_DATE" && "$BLA_VERSION" == "3.7.0" ]]; then
  BLA_RELEASE_DATE=2026-11-30T00:00:00Z
fi
OPENCODE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"

die() {
  echo "error: $*" >&2
  exit 1
}
say() { printf '>> %s\n' "$*"; }
warn() { echo "warning: $*" >&2; }

[[ "$BLA_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || die "BLA_VERSION must be x.y.z (got $BLA_VERSION)"
command -v npm >/dev/null 2>&1 || die "npm not found (install fnm/node first)"
command -v curl >/dev/null 2>&1 || die "curl not found"
command -v sha256sum >/dev/null 2>&1 || die "sha256sum not found"
command -v node >/dev/null 2>&1 || die "node not found"

node -e 'const [a,b,c]=process.versions.node.split(".").map(Number); process.exit((a===22 && (b>23 || (b===23 && c>=4))) || a>=24 ? 0 : 1)' \
  || die "BLA needs Node ^22.23.4 || >=24 (found $(node --version))"

npm_prefix="$(ensure_user_npm_prefix)"
export PATH="${npm_prefix}/bin:${HOME}/.npm-global/bin:${HOME}/.local/bin:${PATH}"

installed="$(bla --version 2>/dev/null | head -1 || true)"
if [[ "$installed" == "$BLA_VERSION" ]]; then
  say "bla-agents ${BLA_VERSION} already installed (pinned)"
else
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  say "download $BLA_TARBALL_URL"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/bla-agents.tgz" "$BLA_TARBALL_URL"
  got="$(sha256sum "$tmp/bla-agents.tgz" | awk '{print $1}')"
  [[ "$got" == "$BLA_TARBALL_SHA256" ]] \
    || die "bla-agents tarball SHA-256 mismatch (got $got want $BLA_TARBALL_SHA256). Refusing to install."
  say "SHA-256 ok"
  npm_args=(install -g)
  [[ -n "$BLA_RELEASE_DATE" ]] && npm_args+=(--before="$BLA_RELEASE_DATE")
  npm "${npm_args[@]}" "$tmp/bla-agents.tgz"
  rm -rf "$tmp"
  trap - EXIT
fi

bla_bin="$(command -v bla || true)"
[[ -n "$bla_bin" ]] || die "bla not on PATH after npm install (add ${npm_prefix}/bin)"
got_ver="$("$bla_bin" --version 2>/dev/null | head -1 || true)"
[[ "$got_ver" == "$BLA_VERSION" ]] \
  || die "bla version mismatch (got ${got_ver:-none} want ${BLA_VERSION})"

if [[ "${SKIP_MCP:-0}" != "1" ]]; then
  command -v python3 >/dev/null 2>&1 || die "python3 required for MCP config merges"
  say "register bla MCP (installed binary)"

  python3 - "$OPENCODE_DIR" "$bla_bin" <<'PY'
import json, sys
from pathlib import Path

opendir, binpath = sys.argv[1:3]
path = Path(opendir) / "opencode.json"
data = {}
if path.is_file():
    try:
        data = json.loads(path.read_text())
    except json.JSONDecodeError as e:
        raise SystemExit(f"bad json {path}: {e}") from e
data.setdefault("$schema", "https://opencode.ai/config.json")
mcp = data.setdefault("mcp", {})
mcp["bla"] = {
    "type": "local",
    "command": [binpath, "mcp"],
    "enabled": True,
}
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(data, indent=2) + "\n")
print(f"wrote {path}")
PY

  python3 - "$bla_bin" <<'PY'
import json, sys
from pathlib import Path

binpath = sys.argv[1]
home = Path.home()
for path, marker_dir in [
    (home / ".claude.json", home / ".claude"),
    (home / ".cursor/mcp.json", home / ".cursor"),
    (home / ".gemini/settings.json", home / ".gemini"),
    (home / ".gemini/config/mcp_config.json", home / ".gemini/config"),
]:
    if not (path.is_file() or marker_dir.is_dir()):
        continue
    data = {"mcpServers": {}}
    if path.is_file():
        try:
            loaded = json.loads(path.read_text())
            if isinstance(loaded, dict):
                data = loaded
                data.setdefault("mcpServers", {})
        except json.JSONDecodeError as e:
            print(f"skip bad json {path}: {e}")
            continue
    servers = data.setdefault("mcpServers", {})
    if isinstance(servers, dict):
        entry = {"command": binpath, "args": ["mcp"]}
        if path.name == ".claude.json":
            entry["type"] = "stdio"
            entry["env"] = {}
            projects = data.get("projects")
            if isinstance(projects, dict):
                for pdata in projects.values():
                    if isinstance(pdata, dict) and isinstance(pdata.get("mcpServers"), dict):
                        pdata["mcpServers"].pop("bla", None)
        servers["bla"] = entry
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data, indent=2) + "\n")
        print(f"wrote {path}")
PY

  if command -v claude >/dev/null 2>&1; then
    say "claude mcp add -s user bla (best-effort)"
    claude mcp remove -s local bla >/dev/null 2>&1 || true
    claude mcp remove -s user bla >/dev/null 2>&1 || true
    claude mcp add -s user bla "$bla_bin" mcp >/dev/null 2>&1 \
      || warn "claude mcp add failed; run: claude mcp add -s user bla $bla_bin mcp"
  fi

  skill_src="$(npm root -g 2>/dev/null || true)/bla-agents/.agents/skills/blind-llm-agents"
  if [[ -f "$skill_src/SKILL.md" ]]; then
    mkdir -p "${HOME}/.agents/skills"
    rm -rf "${HOME}/.agents/skills/blind-llm-agents"
    cp -a "$skill_src" "${HOME}/.agents/skills/blind-llm-agents"
    say "hub skill blind-llm-agents"
    if [[ "${SKIP_SKILL_SYNC:-0}" != "1" && -x "$REPO_ROOT/ai/scripts/sync-agent-skills.sh" ]]; then
      bash "$REPO_ROOT/ai/scripts/sync-agent-skills.sh" >/dev/null \
        || warn "sync-agent-skills failed after BLA"
    fi
  else
    warn "BLA skill not found under $skill_src; CLI/MCP still installed"
  fi
fi

say "install-bla done"
echo "  CLI:  bla inspect-release . | bla audit . | bla harden . --dry-run"
echo "  MCP:  restart agents to load bla_* tools ($bla_bin mcp)"
echo "  docs: https://github.com/qybaihe/bla"
