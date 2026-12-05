#!/usr/bin/env bash
# install-coding-agents.sh — OpenCode + shared MCP + AI CLI verification
#
# Prerequisites from the `aur` section: claude-code, cursor-cli
# (cursor-agent/agent) and antigravity-cli (agy), all in packages/aur.txt.
# Idempotent. Installs the pinned npm OpenCode CLI, writes OpenCode MCP/privacy
# config, links `agent` from cursor-cli, verifies all four CLIs, then refreshes
# Caveman's OpenCode plugin when the caveman installer is available.
#
# Env:
#   OPENCODE_NPM_SPEC         default opencode-ai@1.19.6
#   INSTALL_GEMINI_CLI=1      opt-in: install pinned @google/gemini-cli
#   GEMINI_NPM_SPEC           default @google/gemini-cli@0.71.1
#   INSTALL_GEMINI_EXTENSIONS=1  opt-in: install official security + flutter Gemini CLI extensions
#   REA_AGENTS_VERSION        default 6.10.1 (MCP npx pin; match labs/lab-re)
#   SKIP_CAVEMAN_OPENCODE=1   skip caveman --only opencode
#   CAVEMAN_TAG               forwarded to install-caveman pins (default v4.2.0)
#
# Usage:
#   bash ai/scripts/install-coding-agents.sh
#   INSTALL_GEMINI_CLI=1 bash ai/scripts/install-coding-agents.sh
#   ONLY_CAVEMAN_OPENCODE=1 bash ai/scripts/install-coding-agents.sh   # plugin refresh only

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OPENCODE_NPM_SPEC="${OPENCODE_NPM_SPEC:-opencode-ai@1.19.6}"
GEMINI_NPM_SPEC="${GEMINI_NPM_SPEC:-@google/gemini-cli@0.71.1}"
REA_AGENTS_VERSION="${REA_AGENTS_VERSION:-6.10.1}"
OPENCODE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
JADX_JAR="${XDG_DATA_HOME:-$HOME/.local/share}/rea/jadx-headless-mcp-0.8.0-all.jar"
GHIDRA_INSTALL_DIR="${GHIDRA_INSTALL_DIR:-/opt/ghidra}"
HOPPER_LAUNCHER_PATH="${HOPPER_LAUNCHER_PATH:-/opt/hopper/bin/Hopper}"
HEADROOM_BIN="${HOME}/.local/bin/headroom"

die() {
  echo "error: $*" >&2
  exit 1
}
say() { printf '>> %s\n' "$*"; }
warn() { echo "warning: $*" >&2; }

install_caveman_opencode() {
  say "caveman OpenCode plugin"
  mkdir -p "${OPENCODE_DIR}/skills"
  # Installer refuses to replace hub symlinks; clear only known caveman skill names.
  local s target
  for s in caveman ultracave megacave caveman-commit caveman-review caveman-help \
    caveman-stats caveman-compress cavecrew; do
    target="${OPENCODE_DIR}/skills/${s}"
    if [[ -L "$target" ]]; then
      rm -f "$target"
    fi
  done
  local tmp tag sha got caveman_dir
  caveman_dir="${XDG_DATA_HOME:-$HOME/.local/share}/caveman"
  tag="${CAVEMAN_TAG:-v4.2.0}"
  sha="${CAVEMAN_INSTALL_SHA256:-ee97bd7e6a6dad90f464b0a86b401e0d467f18db8e46178979823c2f23233740}"
  if [[ -f "$caveman_dir/installer/install.js" ]]; then
    CAVEMAN_REF="$tag" node "$caveman_dir/installer/install.js" --only opencode --non-interactive --force \
      || warn "caveman opencode local install failed"
    return 0
  fi
  tmp="$(mktemp)"
  if ! curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp" \
    "https://raw.githubusercontent.com/JuliusBrussee/caveman/${tag}/install.sh"; then
    rm -f "$tmp"
    return 1
  fi
  got="$(sha256sum "$tmp" | awk '{print $1}')"
  if [[ "$got" != "$sha" ]]; then
    rm -f "$tmp"
    warn "caveman install.sh SHA mismatch (got $got); skip OpenCode plugin"
    return 0
  fi
  chmod +x "$tmp"
  bash "$tmp" --only opencode --non-interactive --force || warn "caveman opencode install failed"
  rm -f "$tmp"
}

if [[ "${ONLY_CAVEMAN_OPENCODE:-0}" == "1" ]]; then
  command -v curl >/dev/null 2>&1 || die "curl required"
  install_caveman_opencode
  say "install-coding-agents (opencode plugin only) done"
  exit 0
fi

# shellcheck source=../lib/jdk.sh
source "$REPO_ROOT/ai/lib/jdk.sh"

command -v npm >/dev/null 2>&1 || die "npm required (fnm install 22 first)"
export PATH="${HOME}/.opencode/bin:${HOME}/.npm-global/bin:${HOME}/.local/bin:${PATH}"

# Prefer user-global prefix so install needs no root
if [[ "$(npm config get prefix 2>/dev/null)" == "/usr" ]] || [[ "$(npm config get prefix 2>/dev/null)" == "/usr/local" ]]; then
  mkdir -p "${HOME}/.npm-global"
  npm config set prefix "${HOME}/.npm-global" --location=user
  say "npm prefix → ${HOME}/.npm-global"
fi

say "npm install -g ${OPENCODE_NPM_SPEC}"
npm install -g --allow-scripts=opencode-ai "${OPENCODE_NPM_SPEC}" \
  || npm install -g "${OPENCODE_NPM_SPEC}"

if [[ "${INSTALL_GEMINI_CLI:-0}" == "1" ]]; then
  say "npm install -g ${GEMINI_NPM_SPEC}"
  npm install -g "${GEMINI_NPM_SPEC}"
  if [[ "${INSTALL_GEMINI_EXTENSIONS:-0}" == "1" ]] && command -v gemini >/dev/null 2>&1; then
    say "installing official Gemini CLI extensions (security, flutter)"
    gemini extensions install https://github.com/gemini-cli-extensions/security || warn "gemini security extension failed"
    gemini extensions install https://github.com/gemini-cli-extensions/flutter.git || warn "gemini flutter extension failed"
  fi
fi

command -v opencode >/dev/null 2>&1 || warn "opencode not on PATH yet (add ~/.npm-global/bin)"

JAVA_HOME_JDK="$(pick_jdk21 || true)"
[[ -n "$JAVA_HOME_JDK" ]] || JAVA_HOME_JDK="/usr/lib/jvm/java-21-openjdk"

mkdir -p "${OPENCODE_DIR}/skills"

say "merge OpenCode MCP (headroom + rea@${REA_AGENTS_VERSION})"
python3 - "$OPENCODE_DIR" "$HEADROOM_BIN" "$REA_AGENTS_VERSION" "$JAVA_HOME_JDK" \
  "$GHIDRA_INSTALL_DIR" "$HOPPER_LAUNCHER_PATH" "$JADX_JAR" <<'PY'
import json, sys
from pathlib import Path

opendir, headroom, rea_ver, java, ghidra, hopper, jadx = sys.argv[1:8]
path = Path(opendir) / "opencode.json"
data = {}
if path.is_file():
    try:
        data = json.loads(path.read_text())
    except json.JSONDecodeError as e:
        raise SystemExit(f"bad json {path}: {e}") from e

data.setdefault("$schema", "https://opencode.ai/config.json")
data.setdefault("plugin", [])
data["share"] = "disabled"
data["autoupdate"] = False
exp = data.setdefault("experimental", {})
if not isinstance(exp, dict):
    exp = {}
    data["experimental"] = exp
exp["openTelemetry"] = False
perm = data.setdefault("permission", {})
skill = perm.setdefault("skill", {})
skill.setdefault("*", "allow")

mcp = data.setdefault("mcp", {})
if Path(headroom).is_file():
    mcp["headroom"] = {
        "type": "local",
        "command": [headroom, "mcp", "serve"],
        "enabled": True,
    }
rea_env = {
    "GHIDRA_INSTALL_DIR": ghidra,
    "JAVA_HOME": java,
    "REA_JADX_MCP_JAR": jadx,
}
if Path(hopper).is_file():
    rea_env["HOPPER_LAUNCHER_PATH"] = hopper
mcp["rea"] = {
    "type": "local",
    "command": ["npx", "-y", f"rea-agents@{rea_ver}", "mcp"],
    "enabled": True,
    "environment": rea_env,
}
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(data, indent=2) + "\n")
print(f"wrote {path}")
PY

if [[ "${SKIP_CAVEMAN_OPENCODE:-0}" != "1" ]]; then
  install_caveman_opencode
fi

# cursor-cli ships `cursor-agent`; the repo and its skills use `agent`.
if command -v cursor-agent >/dev/null 2>&1 && ! command -v agent >/dev/null 2>&1; then
  mkdir -p "${HOME}/.local/bin"
  ln -sfn "$(command -v cursor-agent)" "${HOME}/.local/bin/agent"
  say "linked ~/.local/bin/agent → $(command -v cursor-agent)"
fi

# Claude Code, Cursor CLI and Antigravity CLI come from the `aur` section
# (claude-code, cursor-cli, antigravity-cli in packages/aur.txt); OpenCode is
# installed above. Fail if a full AI run did not get them.
missing=()
for _t in claude agent agy opencode; do
  command -v "$_t" >/dev/null 2>&1 || missing+=("$_t")
done
if ((${#missing[@]})); then
  die "missing AI CLIs: ${missing[*]} — run: NO_AI=0 ./install.sh --only aur,ai (or a full install)"
fi
unset _t missing

case "$(command -v opencode)" in
  "$HOME"/*) ;;
  *) warn "opencode is $(command -v opencode) (not the npm/user install)" ;;
esac

say "install-coding-agents done"
echo "  opencode: $(command -v opencode) $(opencode --version 2>/dev/null || true)"
echo "  MCP:      ${OPENCODE_DIR}/opencode.json"
echo "  next:     open a new opencode session"
