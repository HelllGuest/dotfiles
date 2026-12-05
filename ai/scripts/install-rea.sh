#!/usr/bin/env bash
# install-rea.sh — REA (rea-agents) CLI + MCP for detected agents
#
# Prefer lab-re for Ghidra/JADX/JDK backends (bare-metal host stays minimal):
#   lab-re --check
#   lab-re   # then: rea / ghidraRun / jadx / rizin inside the container
#
# This host installer still wires MCP on the workstation when JDK>=21 + tools
# already exist; Slice 2 AI stack does NOT call it by default.
#
# * npm global rea-agents
# * jadx-headless-mcp 0.8.0 JAR (SHA-256 pinned; REA does not download engines itself)
# * rea setup --all-detected --yes (MCP + reverse-engineer-anything skill)
# * environment.d for JADX / Ghidra / Hopper paths (no JAVA_HOME — Android keeps 17)
# * MCP env: JAVA_HOME (JDK>=21), GHIDRA, JADX, HOPPER when present
#
# Optional: INSTALL_HOPPER=1 also runs setup --install-hopper (needs sudo/pkexec).
# Safe to re-run.
#
# Usage:
#   bash ai/scripts/install-rea.sh
#   INSTALL_HOPPER=1 bash ai/scripts/install-rea.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/jdk.sh
source "$REPO_ROOT/ai/lib/jdk.sh"

JADX_VER="0.8.0"
JADX_SHA256="4b9a01c23845c123c217840182d2b5f2c26a7ca20dec3d08810b310fc80a2372"
JADX_URL="https://github.com/1013503897/jadx-headless-mcp/releases/download/v${JADX_VER}/jadx-headless-mcp-${JADX_VER}-all.jar"
# Keep in sync with ai/scripts/install-coding-agents.sh (REA_AGENTS_VERSION)
REA_AGENTS_VERSION="${REA_AGENTS_VERSION:-7.0.0}"
REA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/rea"
JADX_JAR="${REA_DIR}/jadx-headless-mcp-${JADX_VER}-all.jar"
GHIDRA_INSTALL_DIR="${GHIDRA_INSTALL_DIR:-/opt/ghidra}"
HOPPER_LAUNCHER_PATH="${HOPPER_LAUNCHER_PATH:-/opt/hopper/bin/Hopper}"
ENV_D="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d/rea.conf"

die() {
  echo "error: $*" >&2
  exit 1
}
say() { printf '>> %s\n' "$*"; }
warn() { echo "warning: $*" >&2; }

command -v npm >/dev/null 2>&1 || die "npm not found (install fnm/node first)"
command -v curl >/dev/null 2>&1 || die "curl not found"

JAVA_HOME_JDK="$(pick_jdk21)" || die "need full JDK >= 21 under /usr/lib/jvm (for Ghidra/REA)"
say "JDK for REA/Ghidra: $JAVA_HOME_JDK"

say "npm install -g rea-agents@${REA_AGENTS_VERSION}"
npm install -g "rea-agents@${REA_AGENTS_VERSION}"

mkdir -p "$REA_DIR"
if [[ -f "$JADX_JAR" ]]; then
  echo "$JADX_SHA256  $JADX_JAR" | sha256sum -c -
else
  say "download jadx-headless-mcp ${JADX_VER}"
  curl -fL --proto '=https' --tlsv1.2 \
    -A "Mozilla/5.0 (compatible; dotfiles-install-rea/1.0)" \
    -o "$JADX_JAR" "$JADX_URL"
  echo "$JADX_SHA256  $JADX_JAR" | sha256sum -c -
fi

mkdir -p "$(dirname "$ENV_D")"
cat >"$ENV_D" <<EOF
REA_JADX_MCP_JAR=${JADX_JAR}
GHIDRA_INSTALL_DIR=${GHIDRA_INSTALL_DIR}
EOF
if [[ -x "$HOPPER_LAUNCHER_PATH" ]]; then
  echo "HOPPER_LAUNCHER_PATH=${HOPPER_LAUNCHER_PATH}" >>"$ENV_D"
fi
say "wrote $ENV_D (no JAVA_HOME — MCP sets JDK 21+; Android shell may keep 17)"

export JAVA_HOME="$JAVA_HOME_JDK"
export GHIDRA_INSTALL_DIR
export REA_JADX_MCP_JAR="$JADX_JAR"
[[ -x "$HOPPER_LAUNCHER_PATH" ]] && export HOPPER_LAUNCHER_PATH

SETUP=(npx -y "rea-agents@${REA_AGENTS_VERSION}" setup --all-detected --yes)
if [[ "${INSTALL_HOPPER:-0}" == "1" ]]; then
  SETUP+=(--install-hopper)
  say "INSTALL_HOPPER=1 — setup will try Hopper package install"
fi
say "rea setup --all-detected"
"${SETUP[@]}"

# Ensure VSCodium gets REA (setup targets VS Code path only)
VSCODIUM_MCP="${XDG_CONFIG_HOME:-$HOME/.config}/VSCodium/User/mcp.json"
if [[ -f "$VSCODIUM_MCP" ]] || [[ -d "$(dirname "$VSCODIUM_MCP")" ]]; then
  rea_mcp_env=(
    --env "JAVA_HOME=$JAVA_HOME_JDK"
    --env "GHIDRA_INSTALL_DIR=$GHIDRA_INSTALL_DIR"
    --env "REA_JADX_MCP_JAR=$JADX_JAR"
  )
  [[ -x "$HOPPER_LAUNCHER_PATH" ]] && rea_mcp_env+=(--env "HOPPER_LAUNCHER_PATH=$HOPPER_LAUNCHER_PATH")
  python3 "$REPO_ROOT/ai/lib/mcp_merge.py" \
    --name rea --command npx --arg=-y --arg "rea-agents@${REA_AGENTS_VERSION}" --arg mcp \
    --path "$VSCODIUM_MCP" --create --strict --preserve-entry "${rea_mcp_env[@]}"
  unset rea_mcp_env
fi

# Patch common MCP configs so ANDROID JAVA_HOME=17 cannot break Ghidra
rea_mcp_paths=(
  "$HOME/.cursor/mcp.json"
  "$HOME/.config/Code/User/mcp.json"
  "$HOME/.config/VSCodium/User/mcp.json"
  "$HOME/.gemini/config/mcp_config.json"
  "$HOME/.gemini/settings.json"
  "$HOME/.claude.json"
  "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json"
)
rea_mcp_env=(
  --env "JAVA_HOME=$JAVA_HOME_JDK"
  --env "GHIDRA_INSTALL_DIR=$GHIDRA_INSTALL_DIR"
  --env "REA_JADX_MCP_JAR=$JADX_JAR"
)
[[ -x "$HOPPER_LAUNCHER_PATH" ]] && rea_mcp_env+=(--env "HOPPER_LAUNCHER_PATH=$HOPPER_LAUNCHER_PATH")
rea_mcp_args=(
  --name rea --update-existing --env-only --require-substr rea-agents
  --command npx --arg=-y --arg "rea-agents@${REA_AGENTS_VERSION}" --arg mcp
)
for _p in "${rea_mcp_paths[@]}"; do rea_mcp_args+=(--path "$_p"); done
python3 "$REPO_ROOT/ai/lib/mcp_merge.py" "${rea_mcp_args[@]}" "${rea_mcp_env[@]}"
unset _p rea_mcp_args rea_mcp_env rea_mcp_paths

say "rea doctor"
if command -v rea >/dev/null 2>&1; then
  doc_env=(
    "JAVA_HOME=$JAVA_HOME_JDK"
    "REA_JADX_MCP_JAR=$JADX_JAR"
    "GHIDRA_INSTALL_DIR=$GHIDRA_INSTALL_DIR"
  )
  [[ -x "$HOPPER_LAUNCHER_PATH" ]] && doc_env+=("HOPPER_LAUNCHER_PATH=$HOPPER_LAUNCHER_PATH")
  env "${doc_env[@]}" rea doctor --format json 2>/dev/null | python3 -c '
import json,sys
d=json.load(sys.stdin)
print("healthy", d.get("healthy"), "env", d.get("environment_healthy"))
for c in d.get("checks",[]):
  if not c.get("ok"):
    print("FAIL", c.get("name"), c.get("classification"), (c.get("detail") or "")[:80])
' || warn "rea doctor failed"
else
  warn "rea not on PATH yet — open a new shell or ensure npm global bin is on PATH"
fi

say "install-rea done — restart agents to load MCP"
echo "  skill: ~/.agents/skills/reverse-engineer-anything"
echo "  then:  bash ai/scripts/sync-agent-skills.sh   # mirror REA skill to Cursor/Claude"
