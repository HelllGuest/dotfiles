# 20-ai-tooling.sh — sourced by scripts/check.sh at top level, in name order:
# shares check_fail/CHECK_FAILED, MODE and REPO_ROOT with the other checks.
# shellcheck shell=bash
# AI CLIs, Headroom, agent skills, OpenCode/Gemini/Antigravity, MCP configs.

echo "--- AI tooling (optional) ---"
if no_ai; then
  echo "○ AI tooling left out (./install.sh --no-ai; NO_AI=0 ./install.sh adds it back)"
  return 0
fi
for bin in claude agent cursor gemini agy opencode rtk headroom bla; do
  if command -v "$bin" >/dev/null 2>&1; then
    ver="$($bin --version 2>/dev/null | head -1 || true)"
    echo "✓ $bin is installed${ver:+ ($ver)}"
  else
    echo "○ $bin not installed (optional)"
  fi
done
if command -v headroom >/dev/null 2>&1; then
  echo "  shell: hr-claude | hr-cursor | hr-opencode | hr-agy | hr-proxy"
  # Optional: hr-* wrappers start their own proxy. A persistent one is either
  # headroom's install preset (headroom-default) or the repo's hr-proxy unit.
  _hr_unit=""
  for _u in headroom-default.service hr-proxy.service; do
    systemctl --user is-enabled --quiet "$_u" 2>/dev/null && {
      _hr_unit=$_u
      break
    }
  done
  if [[ -n $_hr_unit ]]; then
    echo "✓ persistent Headroom proxy: $_hr_unit ($(systemctl --user is-active "$_hr_unit" 2>/dev/null))"
  else
    echo "○ no persistent Headroom proxy (optional; hr-* wrappers start one) — systemctl --user enable --now hr-proxy.service"
  fi
  unset _hr_unit _u
  echo "  doctor: headroom doctor"
else
  echo "  install/upgrade: bash ai/scripts/headroom-setup.sh"
fi

AGENTS_SKILLS="${HOME}/.agents/skills"
check_agent_skill() {
  local name=$1 hint=$2
  if [[ -f "${AGENTS_SKILLS}/${name}/SKILL.md" ]]; then
    echo "✓ skill $name"
  else
    echo "○ skill $name missing (optional: $hint)"
  fi
}
check_agent_skill caveman "bash ai/scripts/install-caveman.sh"
check_agent_skill ponytail "bash ai/scripts/install-ponytail.sh"
check_agent_skill android-compose-design "bash ai/scripts/install-android-ui-skills.sh"
check_agent_skill material-3 "bash ai/scripts/install-android-ui-skills.sh"
check_agent_skill android-cli "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill gemini-api-dev "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill unsafe-rust-review "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill ai-systems-security "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill reverse-engineer-anything "lab-re (or optional: bash ai/scripts/install-rea.sh)"
check_agent_skill dwarf-expert "bash ai/scripts/install-re-skills.sh"
check_agent_skill firebase-apk-scanner "bash ai/scripts/install-re-skills.sh"
check_agent_skill leanrea "bash ai/scripts/install-re-skills.sh"
check_agent_skill reverse-engineering "bash ai/scripts/install-re-skills.sh"
check_agent_skill android-reverse-engineering "bash ai/scripts/install-re-skills.sh"
check_agent_skill ghidra-iterative-re "bash ai/scripts/install-re-skills.sh"
check_agent_skill firmware-extraction "bash ai/scripts/install-re-skills.sh"
check_agent_skill firmware-static-analysis "bash ai/scripts/install-re-skills.sh"
check_agent_skill firmware-emulation "bash ai/scripts/install-re-skills.sh"
check_agent_skill firmware-security-reports "bash ai/scripts/install-re-skills.sh"
check_agent_skill ghidra-re "bash ai/scripts/install-re-skills.sh"
check_agent_skill firmware-pentest "bash ai/scripts/install-re-skills.sh"
check_agent_skill malware-analysis "bash ai/scripts/install-re-skills.sh"
check_agent_skill mobile-reverse "bash ai/scripts/install-re-skills.sh"
check_agent_skill memory-forensics "bash ai/scripts/install-re-skills.sh"
check_agent_skill meson "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill arch-linux-triage "bash ai/scripts/install-ecosystem-skills.sh"
check_agent_skill agent-browser "bash ai/scripts/install-ecosystem-skills.sh"

check_skill_mirror() {
  local label=$1 dir=$2
  if [[ -f "${dir}/caveman/SKILL.md" ]]; then
    echo "✓ ${label} (caveman)"
  else
    echo "○ ${label} missing (bash ai/scripts/sync-agent-skills.sh)"
  fi
}
check_skill_mirror "Claude skills" "${HOME}/.claude/skills"
check_skill_mirror "Cursor skills" "${HOME}/.cursor/skills"
check_skill_mirror "OpenCode skills" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills"
check_skill_mirror "Gemini CLI skills" "${HOME}/.gemini/skills"
check_skill_mirror "Antigravity skills" "${HOME}/.gemini/config/skills"
if command -v obscura >/dev/null 2>&1; then
  echo "✓ obscura ($(obscura --version 2>/dev/null | head -1))"
else
  echo "○ obscura missing (bash ai/scripts/install-obscura.sh)"
fi
if command -v foxcage >/dev/null 2>&1; then
  echo "✓ foxcage ($(foxcage --version 2>/dev/null | head -1))"
else
  echo "○ foxcage missing (bash provision/scripts/install-foxcage.sh)"
fi
opencode_json="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json"
if [[ -f "$opencode_json" ]] && grep -q '"obscura"' "$opencode_json"; then
  echo "✓ OpenCode MCP obscura"
else
  echo "○ OpenCode MCP obscura missing (bash ai/scripts/install-obscura.sh)"
fi
if [[ -f "$opencode_json" ]] && grep -q '"bla"' "$opencode_json"; then
  echo "✓ OpenCode MCP bla"
else
  echo "○ OpenCode MCP bla missing (bash ai/scripts/install-bla.sh)"
fi
check_agent_skill obscura-host "bash ai/scripts/install-obscura.sh"
check_agent_skill blind-llm-agents "bash ai/scripts/install-bla.sh"
