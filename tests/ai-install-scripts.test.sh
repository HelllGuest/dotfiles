#!/usr/bin/env bash
# Smoke: AI installer scripts parse + pinned digests/refs stay wired.
set -euo pipefail
# Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
# fake HOME is honored (otherwise they write into the real ~/.config).
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
# shellcheck source=lib/stageb.sh
source "$ROOT/tests/lib/stageb.sh"

for f in \
  "$ROOT/ai/scripts/sync-agent-skills.sh" \
  "$ROOT/ai/scripts/install-caveman.sh" \
  "$ROOT/ai/scripts/install-ponytail.sh" \
  "$ROOT/ai/scripts/install-android-ui-skills.sh" \
  "$ROOT/ai/scripts/install-rea.sh" \
  "$ROOT/ai/scripts/install-coding-agents.sh" \
  "$ROOT/ai/scripts/install-ecosystem-skills.sh" \
  "$ROOT/ai/scripts/install-re-skills.sh" \
  "$ROOT/provision/scripts/install-re-extras.sh" \
  "$ROOT/ai/scripts/install-ghidra-cli.sh" \
  "$ROOT/ai/scripts/install-obscura.sh" \
  "$ROOT/ai/scripts/install-bla.sh" \
  "$ROOT/labs/scripts/kali-disposable.sh"; do
  [[ -f "$f" ]] || fail "missing $f"
  [[ -x "$f" ]] || fail "not executable: $f"
  bash -n "$f" || fail "bash -n failed: $f"
done

[[ -f "$ROOT/packages/agent-skills.txt" ]] || fail "missing packages/agent-skills.txt"
[[ -f "$ROOT/packages/agent-skills-re.txt" ]] || fail "missing packages/agent-skills-re.txt"
grep -q 'cloudflare/skills' "$ROOT/packages/agent-skills.txt" \
  || fail "agent-skills manifest missing cloudflare pack"

grep -q 'CAVEMAN_TAG:-v5.1.0' "$ROOT/ai/scripts/install-caveman.sh" \
  || fail "caveman tag pin missing"
grep -q '6d99df3d55efc8aff16b19da320e36b9a1a45852c4038fe8a4253a30d615238a' \
  "$ROOT/ai/scripts/install-caveman.sh" || fail "caveman SHA-256 pin missing"
grep -q 'SKIP_SKILL_SYNC' "$ROOT/ai/scripts/install-caveman.sh" \
  || fail "caveman SKIP_SKILL_SYNC missing"

grep -q 'PONYTAIL_TAG:-v5.3.3' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail tag pin missing"
grep -q 'PONYTAIL_COMMIT="${PONYTAIL_COMMIT:-[0-9a-f]\{40\}}"' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail commit pin missing"
grep -q 'refusing a moved tag' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail must refuse a moved tag"
! grep -q 'gemini extensions install https://github.com/DietrichGebert/ponytail' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail gemini extension must install from verified local checkout, not unpinned GitHub HEAD"
grep -q 'SKIP_SKILL_SYNC' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail SKIP_SKILL_SYNC missing"
grep -q 'agy plugin install' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail must use agy plugin install when agy is available"
grep -q 'install-ponytail.sh' <(stageb_source "$ROOT") \
  || fail "install.sh must call install-ponytail.sh"
grep -q 'claude mcp add -s user obscura' "$ROOT/ai/scripts/install-obscura.sh" \
  || fail "install-obscura.sh must register obscura at Claude user scope (-s user)"
grep -q 'OBSCURA_VERSION:-v0.2.8' "$ROOT/ai/scripts/install-obscura.sh" \
  || fail "install-obscura.sh must pin OBSCURA_VERSION"
grep -q 'd0238212da6f6951928826c992071d0cf77f6fd6f7061899758799dbbd25c245' \
  "$ROOT/ai/scripts/install-obscura.sh" || fail "install-obscura.sh missing stealth x86_64 SHA-256 pin"
grep -q 'sha256sum' "$ROOT/ai/scripts/install-obscura.sh" \
  || fail "install-obscura.sh must verify SHA-256 before install"
grep -q 'BLA_VERSION:-3.7.0' "$ROOT/ai/scripts/install-bla.sh" \
  || fail "install-bla.sh must pin BLA_VERSION"
grep -q 'f555a7030ed124f610e9d370d0a9499686cece15db75a6cc325a1f3b893c8d49' \
  "$ROOT/ai/scripts/install-bla.sh" || fail "install-bla.sh missing tarball SHA-256 pin"
grep -q -- '--name bla --command "$bla_bin"' "$ROOT/ai/scripts/install-bla.sh" \
  || fail "install-bla.sh must register the installed binary, not npx"
grep -q -- '--before' "$ROOT/ai/scripts/install-bla.sh" \
  || fail "install-bla.sh must pin transitive npm deps with --before"
grep -q 'setup --all-detected' "$ROOT/ai/scripts/install-bla.sh" \
  && fail "install-bla.sh must not run bla setup (it registers npx and Codex)" || true
grep -q 'ai/lib/npm.sh' "$ROOT/ai/scripts/install-bla.sh" "$ROOT/ai/scripts/install-coding-agents.sh" \
  || fail "AI installers must share ai/lib/npm.sh"
for _f in install-obscura install-rea install-bla headroom-setup; do
  grep -q 'ai/lib/mcp_merge.py' "$ROOT/ai/scripts/$_f.sh" \
    || fail "$_f.sh must use the shared MCP merge helper"
done
unset _f
grep -q 'install-bla.sh' <(stageb_source "$ROOT") \
  || fail "install.sh must call install-bla.sh"
grep -q '^install_ego_zip "blur-my-shell@aunetx"' "$ROOT/desktop/scripts/fetch-gnome-extensions.sh" \
  || fail "fetch-gnome-extensions must fetch Blur My Shell from EGO"
grep -q 'GIT_SETUP_NONINTERACTIVE' "$ROOT/desktop/scripts/git-setup.sh" \
  || fail "git-setup must support GIT_SETUP_NONINTERACTIVE"
grep -q 'CONFIGURE_UI' "$ROOT/provision/scripts/configure.sh" \
  || fail "configure.sh must honor CONFIGURE_UI"
grep -q 'fail_step "configure.sh failed' <(stageb_source "$ROOT") \
  || fail "install.sh CONFIGURE=1 must fail_step when configure.sh fails"
grep -q 'PASS_HEADLESS' "$ROOT/provision/scripts/vm-stageb-guest.sh" \
  || fail "vm-stageb-guest must emit PASS_HEADLESS for headless-only install failures"
grep -q 'PASS_CONFIGURE' "$ROOT/provision/scripts/vm-stageb-guest.sh" "$ROOT/provision/scripts/vm-stageb-run.sh" \
  && fail "PASS_CONFIGURE (passes any install failure) must be gone" || true
grep -q '_lab_fw' "$ROOT/security/lib/lab-malware-zone.sh" \
  || fail "lab-malware-zone must use _lab_fw (sudo when not root)"
grep -q 'sudo firewall-cmd' "$ROOT/security/lib/lab-malware-zone.sh" \
  || fail "lab-malware-zone _lab_fw must fall back to sudo firewall-cmd"
grep -q '192.168.200.0/24' "$ROOT/security/lib/lab-malware-zone.sh" \
  || fail "lab-malware-zone must bind source 192.168.200.0/24"
grep -q 'fail_step' <(stageb_source "$ROOT") \
  || fail "install.sh must track critical failures via fail_step"
grep -q 'INSTALL_FAILED' <(stageb_source "$ROOT") \
  || fail "install.sh must exit non-zero when critical steps fail"
grep -q 'opencode/AGENTS.md' "$ROOT/ai/scripts/sync-agent-skills.sh" \
  || fail "sync-agent-skills.sh must sync shared AGENTS.md into opencode/AGENTS.md"

grep -q 'OPENCODE_NPM_SPEC:-opencode-ai@1.19.6' \
  "$ROOT/ai/scripts/install-coding-agents.sh" || fail "opencode npm pin missing"
for _p in claude-code cursor-cli antigravity-cli; do
  grep -qx "$_p" "$ROOT/packages/aur.txt" || fail "packages/aur.txt missing $_p"
  grep -q "$_p" "$ROOT/provision/lib/no-ai.sh" || fail "NO_AI_AUR_PACKAGES missing $_p"
done
unset _p
! grep -q 'KIMI_NPM_SPEC\|CODEX_NPM_SPEC' "$ROOT/ai/scripts/install-coding-agents.sh" \
  || fail "install-coding-agents.sh must not install Kimi or Codex"
grep -q 'claude plugin install caveman failed' "$ROOT/ai/scripts/install-caveman.sh" \
  || fail "caveman plugin failure must be reported"
grep -q 'claude plugin install ponytail failed' "$ROOT/ai/scripts/install-ponytail.sh" \
  || fail "ponytail plugin failure must be reported"

# Behavioral: install-coding-agents links agent from cursor-agent and fails if
# one of claude/agent/agy/opencode is missing.
_ica="$(mktemp -d)"
_ica_bin="$_ica/home/.local/bin"
mkdir -p "$_ica_bin"
for _t in claude agy cursor-agent; do
  printf '#!/bin/sh\nexit 0\n' >"$_ica_bin/$_t"
done
printf '#!/bin/sh\n[ "$1" = --version ] && echo 1.19.6\nexit 0\n' >"$_ica_bin/opencode"
cat >"$_ica_bin/npm" <<'STUB'
#!/bin/sh
if [ "$1" = config ] && [ "$2" = get ] && [ "$3" = prefix ]; then
  printf '%s\n' "$HOME/.npm-global"
fi
exit 0
STUB
chmod +x "$_ica_bin/"*
_ica_run() {
  # Minimal PATH: the host's own ~/.local/bin/agent must not hide the link logic.
  env -i HOME="$_ica/home" PATH="$_ica_bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$_ica/home/.config" XDG_DATA_HOME="$_ica/home/.local/share" \
    XDG_STATE_HOME="$_ica/home/.local/state" SKIP_CAVEMAN_OPENCODE=1 \
    bash "$ROOT/ai/scripts/install-coding-agents.sh" 2>&1
}
if ! _ica_run >"$_ica/ok.out"; then
  echo "--- ok run ---" >&2
  cat "$_ica/ok.out" >&2
  fail "install-coding-agents must pass with all four CLIs"
fi
[[ -L "$_ica_bin/agent" ]] || fail "install-coding-agents must link agent"
[[ "$(readlink -f "$_ica_bin/agent")" == "$(readlink -f "$_ica_bin/cursor-agent")" ]] \
  || fail "agent must point at cursor-agent"
rm -f "$_ica_bin/agy"
if _ica_run >"$_ica/bad.out" 2>&1; then
  echo "--- bad run ---" >&2
  cat "$_ica/bad.out" >&2
  fail "install-coding-agents must fail when a CLI is missing"
fi
grep -q 'missing AI CLIs: agy' "$_ica/bad.out" \
  || fail "install-coding-agents must name the missing CLI"
rm -rf "$_ica"

# Behavioral: ai-stack keeps going after a coding-agents failure so Ponytail runs.
_as="$(mktemp -d)"
mkdir -p "$_as/ai/scripts" "$_as/ai/lib" "$_as/provision/lib" "$_as/home"
cp "$ROOT/ai/scripts/ai-stack-setup.sh" "$_as/ai/scripts/"
cp "$ROOT/ai/lib/pipx.sh" "$_as/ai/lib/"
cp "$ROOT/provision/lib/dmi.sh" "$_as/provision/lib/"
printf '#!/bin/sh\nexit 0\n' >"$_as/ai/scripts/sync-agent-skills.sh"
printf '#!/bin/sh\nexit 0\n' >"$_as/ai/scripts/headroom-setup.sh"
printf '#!/bin/sh\nexit 1\n' >"$_as/ai/scripts/install-coding-agents.sh"
printf '#!/bin/sh\n: >"$HOME/ponytail-ran"\nexit 0\n' >"$_as/ai/scripts/install-ponytail.sh"
chmod +x "$_as/ai/scripts/"*
if env -i HOME="$_as/home" PATH="$PATH" DMI_SYSFS_ROOT="$_as/none" \
  XDG_CONFIG_HOME="$_as/home/.config" XDG_DATA_HOME="$_as/home/.local/share" \
  bash "$_as/ai/scripts/ai-stack-setup.sh" >"$_as/out" 2>&1; then
  cat "$_as/out" >&2
  fail "ai-stack-setup must fail when coding agents fail"
fi
[[ -e "$_as/home/ponytail-ran" ]] \
  || fail "ai-stack-setup must still run Ponytail after coding-agents fails"
rm -rf "$_as"

# Behavioral: headroom-setup fails when MCP registration fails.
_hr="$(mktemp -d)"
mkdir -p "$_hr/ai/scripts" "$_hr/ai/lib" "$_hr/home/.local/bin"
cp "$ROOT/ai/scripts/headroom-setup.sh" "$_hr/ai/scripts/"
cp "$ROOT/ai/lib/pipx.sh" "$_hr/ai/lib/"
printf '#!/bin/sh\nexit 0\n' >"$_hr/ai/scripts/install-headroom.sh"
printf '#!/bin/sh\n[ "$1" = mcp ] && exit 1\nexit 0\n' >"$_hr/home/.local/bin/headroom"
chmod +x "$_hr/ai/scripts/install-headroom.sh" "$_hr/home/.local/bin/headroom"
if env -i HOME="$_hr/home" PATH="$_hr/home/.local/bin:$PATH" \
  XDG_CONFIG_HOME="$_hr/home/.config" XDG_DATA_HOME="$_hr/home/.local/share" \
  bash "$_hr/ai/scripts/headroom-setup.sh" >"$_hr/out" 2>&1; then
  cat "$_hr/out" >&2
  fail "headroom-setup must fail when MCP registration fails"
fi
grep -q 'headroom MCP registration failed' "$_hr/out" \
  || fail "headroom-setup must report the MCP failure"
rm -rf "$_hr"
grep -q 'ONLY_CAVEMAN_OPENCODE' "$ROOT/ai/scripts/install-coding-agents.sh" \
  || fail "coding-agents opencode-plugin mode missing"
grep -q 'owner/repo:skill1,skill2' "$ROOT/ai/scripts/install-ecosystem-skills.sh" \
  || fail "install-ecosystem-skills must document selective skill filter"
grep -q 'mohitmishra786/low-level-dev-skills' "$ROOT/packages/agent-skills.txt" \
  || fail "agent-skills must include low-level (Meson/QEMU) pack"
grep -q 'vercel-labs/agent-browser' "$ROOT/packages/agent-skills.txt" \
  || fail "agent-skills must include agent-browser"
grep -q 'wshobson/agents:memory-forensics' "$ROOT/packages/agent-skills-re.txt" \
  || fail "agent-skills-re must include memory-forensics"
# Selective filter parse (same as install-ecosystem / install-re)
_parse_entry() {
  local entry=$1 pack skills_spec
  pack="${entry%%:*}"
  skills_spec=""
  [[ "$entry" == *:* ]] && skills_spec="${entry#*:}"
  printf '%s\t%s\n' "$pack" "$skills_spec"
}
[[ "$(_parse_entry 'owner/repo')" == $'owner/repo\t' ]] \
  || fail "ecosystem parse: bare owner/repo"
[[ "$(_parse_entry 'owner/repo:a,b')" == $'owner/repo\ta,b' ]] \
  || fail "ecosystem parse: owner/repo:skill1,skill2"
[[ "$(_parse_entry 'owner/repo@v1:a')" == $'owner/repo@v1\ta' ]] \
  || fail "ecosystem parse: owner/repo@ref:skill"
unset -f _parse_entry
grep -q 'malware-analysis' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must probe malware-analysis"
grep -q 'memory-forensics' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must probe memory-forensics"
grep -q 'vscode-settings-merge.sh' "$ROOT/ai/rules/install.sh" \
  || fail "ai-rules/install.sh must source shared vscode-settings-merge.sh"
grep -q 'vscode_is_cursor_settings_path' "$ROOT/ai/rules/lib/vscode-settings-merge.sh" \
  || fail "vscode-settings-merge must gate Cursor-only keys"
[[ -f "$ROOT/ai/lib/agent-skills.sh" ]] \
  || fail "missing ai/lib/agent-skills.sh (must be committed)"
[[ -f "$ROOT/ai/rules/lib/vscode-settings-merge.sh" ]] \
  || fail "missing ai-rules/lib/vscode-settings-merge.sh (must be committed)"
grep -q 'lib/agent-skills.sh' "$ROOT/ai/scripts/install-ecosystem-skills.sh" \
  || fail "ecosystem installer must source lib/agent-skills.sh"
grep -q 'lib/agent-skills.sh' "$ROOT/ai/scripts/install-re-skills.sh" \
  || fail "RE skills installer must source lib/agent-skills.sh"
# Wrong REPO_ROOT must still load merge lib via BASH_SOURCE fallback
_bad_root="$(
  REPO_ROOT=/tmp bash -c "
    source '$ROOT/security/lib/telemetry.sh'
    echo \"\$REPO_ROOT\"
    type telemetry_merge_vscode_settings >/dev/null
  "
)" || fail "telemetry.sh must recover from wrong REPO_ROOT"
[[ "$_bad_root" == "$ROOT" ]] \
  || fail "telemetry fallback REPO_ROOT want $ROOT got $_bad_root"
unset _bad_root
# Shared parse helper (source lib; avoid nameref-self names)
# shellcheck source=/dev/null
source "$ROOT/ai/lib/agent-skills.sh"
parsed_pack=""
parsed_args=()
agent_skills_parse_entry 'owner/repo:a,b' parsed_pack parsed_args
[[ "$parsed_pack" == "owner/repo" && "${parsed_args[*]}" == "--skill a --skill b" ]] \
  || fail "agent_skills_parse_entry failed for owner/repo:a,b"
unset parsed_pack parsed_args
! grep -q 'kimi-code-cli' "$ROOT/ai/lib/agent-skills.sh" \
  || fail "agent-skills lib must not target kimi-code-cli"
grep -q 'AGENT_SKILLS_CLI_AGENTS=(-a cursor -a claude-code -a opencode)' "$ROOT/ai/lib/agent-skills.sh" \
  || fail "agent-skills lib must target cursor, claude-code, opencode"

grep -q '9a9f6c4f7afff72a4d38304add19b2eb740693e5' \
  "$ROOT/ai/scripts/install-android-ui-skills.sh" || fail "compose commit pin missing"
grep -q 'MATERIAL_3_SKILL_REF:-v1.1.1' \
  "$ROOT/ai/scripts/install-android-ui-skills.sh" || fail "material-3 tag pin missing"
grep -q 'SKIP_SKILL_SYNC' "$ROOT/ai/scripts/install-android-ui-skills.sh" \
  || fail "android-ui SKIP_SKILL_SYNC missing"

grep -q 'SKIP_SKILL_SYNC=1' <(stageb_source "$ROOT") || fail "install.sh must batch skill sync"
# Pre-sync (kit fallback) + post-sync (hub mirror after AI)
sync_count="$(grep -c 'bash ai/scripts/sync-agent-skills.sh' <(stageb_source "$ROOT") || true)"
[[ "$sync_count" -eq 2 ]] \
  || fail "install.sh must call sync-agent-skills.sh twice (pre + post AI)"
grep -q '3\.5 Kit skills first' <(stageb_source "$ROOT") \
  || fail "install.sh missing pre-AI sync block (3.5)"
grep -q '3\.5h Hub mirror after AI' <(stageb_source "$ROOT") \
  || fail "install.sh missing post-AI sync block (3.5h)"
# Headroom merges into agent dirs that sync-agent-skills mkdir -p creates.
(($(grep -n -m1 'Agent skills pre-sync' <(stageb_source "$ROOT") | cut -d: -f1) < \
$(grep -n -m1 'Headroom setup' <(stageb_source "$ROOT") | cut -d: -f1))) \
  || fail "install.sh must run sync-agent-skills before headroom-setup"
grep -q 'install-coding-agents.sh' <(stageb_source "$ROOT") \
  || fail "install.sh must call install-coding-agents.sh"
grep -q 'install-ecosystem-skills.sh' <(stageb_source "$ROOT") \
  || fail "install.sh must call install-ecosystem-skills.sh"
grep -q 'opencode' "$ROOT/ai/scripts/sync-agent-skills.sh" \
  || fail "sync-agent-skills must mirror opencode"
grep -q 'check_agent_skill' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh || fail "check.sh skill probes missing"
grep -q 'OpenCode skills' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh || fail "check.sh opencode probe missing"
! grep -q 'Kimi Code skills\|Codex skills\|kiro-cli' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must not probe removed agents (kimi/codex/kiro)"

# Privacy / telemetry unification
[[ -f "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" ]] \
  || fail "missing stow/privacy telemetry-optout.conf"
[[ -f "$ROOT/security/lib/telemetry.sh" ]] || fail "missing security/lib/telemetry.sh"
[[ -x "$ROOT/security/scripts/privacy-hardener.sh" ]] || fail "privacy-hardener.sh not executable"
bash -n "$ROOT/security/scripts/privacy-hardener.sh" || fail "bash -n privacy-hardener.sh"
grep -q '90-telemetry-optout.conf' "$ROOT/stow/zsh/.shell-exports" \
  || fail ".shell-exports must source telemetry-optout.conf"
grep -q 'LESSHISTFILE=-' "$ROOT/stow/zsh/.shell-exports" \
  || fail ".shell-exports must disable LESSHISTFILE"
grep -q 'umask 077' "$ROOT/stow/bash/.bashrc" \
  || fail "bash must umask 077"
grep -q "HISTIGNORE=.*\*--password\*" "$ROOT/stow/bash/.bashrc" \
  || fail "bash HISTIGNORE must use *--password*"
# Bare glob entry :*password*: (not :*--password*:)
grep -qE "HISTIGNORE='[^']*:[*]password[*]:" "$ROOT/stow/bash/.bashrc" \
  && fail "bash HISTIGNORE must not use over-broad :*password*:"
grep -q 'HISTORY_IGNORE' "$ROOT/stow/zsh/.zsh-plugins" \
  || fail "zsh must set HISTORY_IGNORE"
grep -q 'API_KEY=*' "$ROOT/stow/zsh/.zsh-plugins" \
  || fail "zsh HISTORY_IGNORE must prefer API_KEY= form"
grep -q 'auto_sync = false' "$ROOT/stow/atuin/.config/atuin/config.toml" \
  || fail "atuin must disable auto_sync"
grep -q 'update_check = false' "$ROOT/stow/atuin/.config/atuin/config.toml" \
  || fail "atuin must disable update_check"
grep -q 'secrets_filter = true' "$ROOT/stow/atuin/.config/atuin/config.toml" \
  || fail "atuin must enable secrets_filter"
grep -q '(?i)--token' "$ROOT/stow/atuin/.config/atuin/config.toml" \
  || fail "atuin history_filter must include --token canary"
grep -qE '"\(\?i\)password"' "$ROOT/stow/atuin/.config/atuin/config.toml" \
  && fail "atuin must not use bare (?i)password filter"
grep -q 'telemetry_ensure_atuin' "$ROOT/security/lib/telemetry.sh" \
  || fail "telemetry.sh missing atuin helper"
grep -q 'kit_real' "$ROOT/security/lib/telemetry.sh" \
  || fail "ensure_atuin must realpath-compare kit (no stow rewrite)"
grep -q 'Shell (bash/zsh) privacy' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh missing shell privacy section"
# Behavioral: ensure_atuin must not rewrite stow-backed config
(
  export REPO_ROOT="$ROOT"
  # Fake HOME with the stow symlink, never the real ~/.config/atuin (which is
  # only safe here when it happens to be stow-backed by this same checkout).
  HOME="$(mktemp -d)"
  export HOME
  trap 'rm -rf -- "$HOME"' EXIT
  mkdir -p "$HOME/.config/atuin"
  ln -s "$ROOT/stow/atuin/.config/atuin/config.toml" "$HOME/.config/atuin/config.toml"
  # shellcheck source=/dev/null
  source "$ROOT/security/lib/telemetry.sh"
  before="$(cksum "$ROOT/stow/atuin/.config/atuin/config.toml")"
  telemetry_ensure_atuin || fail "telemetry_ensure_atuin failed on stow-backed cfg"
  after="$(cksum "$ROOT/stow/atuin/.config/atuin/config.toml")"
  [[ "$before" == "$after" ]] || fail "ensure_atuin rewrote stow atuin kit"
)
# Behavioral: non-stow merge gets canary without needing full clobber
(
  export REPO_ROOT="$ROOT"
  # shellcheck source=/dev/null
  source "$ROOT/security/lib/telemetry.sh"
  tmpdir="$(mktemp -d)"
  cfg="$tmpdir/config.toml"
  printf '%s\n' 'dialect = "uk"' 'auto_sync = true' 'history_filter = ["^ls"]' >"$cfg"
  # Point XDG at tmp so ensure uses our file
  export XDG_CONFIG_HOME="$tmpdir"
  mkdir -p "$tmpdir/atuin"
  mv "$cfg" "$tmpdir/atuin/config.toml"
  telemetry_ensure_atuin || fail "ensure_atuin merge failed"
  grep -qE '^auto_sync[[:space:]]*=[[:space:]]*false' "$tmpdir/atuin/config.toml" \
    || fail "merge did not set auto_sync=false"
  grep -q '(?i)--token' "$tmpdir/atuin/config.toml" \
    || fail "merge did not copy secret history_filter"
  rm -rf "$tmpdir"
)
# bash and zsh both load shared exports (telemetry)
grep -q 'shell-exports' "$ROOT/stow/bash/.bashrc" \
  || fail "bashrc must source shell-exports"
grep -q 'shell-exports' "$ROOT/stow/zsh/.zshrc" \
  || fail "zshrc must source shell-exports"
grep -q 'DO_NOT_TRACK=1' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing DO_NOT_TRACK"
grep -q 'OTEL_SDK_DISABLED=true' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing OTEL_SDK_DISABLED"
grep -q 'GOTELEMETRY=off' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing GOTELEMETRY"
grep -q 'HEADROOM_TELEMETRY=off' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing HEADROOM_TELEMETRY"
grep -q 'TERRAFORM_TELEMETRY_DISABLED=1' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing TERRAFORM_TELEMETRY_DISABLED"
grep -q 'synced \$TELEMETRY_ENV_D from stow/privacy\|synced.*stow/privacy' "$ROOT/security/scripts/privacy-hardener.sh" \
  || fail "privacy-hardener must sync environment.d from stow kit"
grep -q 'GEMINI_TELEMETRY_ENABLED=false' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing GEMINI_TELEMETRY_ENABLED"
grep -q 'DISABLE_NON_ESSENTIAL_MODEL_CALLS=1' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing DISABLE_NON_ESSENTIAL_MODEL_CALLS"
! grep -q 'KIMI_DISABLE_TELEMETRY' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout must not set removed KIMI_DISABLE_TELEMETRY"
grep -q 'OPENCODE_DISABLE_AUTOUPDATE=1' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing OPENCODE_DISABLE_AUTOUPDATE"
grep -q 'CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL=1' \
  "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout missing marketplace autoinstall disable"
grep -q 'skipWebFetchPreflight' "$ROOT/ai/rules/claude-settings.json" \
  || fail "claude-settings missing skipWebFetchPreflight"
grep -q 'privacyMode' "$ROOT/ai/rules/vscode-family-telemetry.json" \
  || fail "vscode-family-telemetry missing privacyMode"
grep -q 'TELEMETRY_CURSOR_KEYS' "$ROOT/security/lib/telemetry.sh" \
  || fail "telemetry.sh must keep Cursor keys separate from VS family"
# Non-Cursor stow settings must not ship cursor.general.*
for _ide in \
  "$ROOT/stow/vscode/.config/Code/User/settings.json" \
  "$ROOT/stow/vscode/.config/VSCodium/User/settings.json" \
  "$ROOT/stow/antigravity/.config/Antigravity IDE/User/settings.json"; do
  grep -q 'cursor.general' "$_ide" \
    && fail "non-Cursor settings must not contain cursor.general: $_ide"
done
unset _ide
# Path gating: Cursor trees only; substring "cursor" must not qualify
# shellcheck source=/dev/null
source "$ROOT/security/lib/telemetry.sh"
_ck() { telemetry_keys_for_settings_path "$1" | grep -c 'cursor\.general' || true; }
[[ "$(_ck "$HOME/.config/Cursor/User/settings.json")" -eq 3 ]] \
  || fail "Cursor path must include TELEMETRY_CURSOR_KEYS"
[[ "$(_ck "$HOME/.cursor/User/settings.json")" -eq 3 ]] \
  || fail ".cursor path must include TELEMETRY_CURSOR_KEYS"
[[ "$(_ck "$ROOT/stow/cursor/.config/Cursor/User/settings.json")" -eq 3 ]] \
  || fail "stow Cursor path must include TELEMETRY_CURSOR_KEYS"
[[ "$(_ck "$HOME/.config/Code/User/settings.json")" -eq 0 ]] \
  || fail "Code path must not include TELEMETRY_CURSOR_KEYS"
[[ "$(_ck "/tmp/my-cursor-theme/Code/User/settings.json")" -eq 0 ]] \
  || fail "substring 'cursor' must not unlock Cursor keys"
unset -f _ck
grep -q 'telemetry_is_cursor_settings_path' "$ROOT/security/lib/telemetry.sh" \
  || fail "telemetry.sh must define telemetry_is_cursor_settings_path"
grep -q 'cursor\.general' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must flag cursor.general in non-Cursor settings"
# Merge strips leftover cursor.general.* on non-Cursor settings
_strip_dir="$(mktemp -d)"
_strip_settings="$_strip_dir/User/settings.json"
mkdir -p "$_strip_dir/User"
printf '%s\n' '{
  "editor.fontSize": 14,
  "cursor.general.privacyMode": "enabled",
  "cursor.general.allowAnonymousUsage": true,
  "cursor.general.enableShadowWorkspace": true
}' >"$_strip_settings"
REPO_ROOT="$ROOT" telemetry_merge_vscode_settings "$_strip_settings" \
  "$ROOT/ai/rules/vscode-family-telemetry.json" \
  || fail "telemetry_merge_vscode_settings failed on strip fixture"
grep -q 'cursor\.general' "$_strip_settings" \
  && fail "merge must strip cursor.general.* from non-Cursor settings"
grep -q '"editor.fontSize": 14' "$_strip_settings" \
  || fail "merge must keep unrelated user keys when stripping"
# Symlinked settings.json (stow): merge must preserve the symlink, not replace with a regular file
_sym_target="$_strip_dir/stow_settings.json"
mv "$_strip_settings" "$_sym_target"
ln -s "$_sym_target" "$_strip_settings"
REPO_ROOT="$ROOT" telemetry_merge_vscode_settings "$_strip_settings" \
  "$ROOT/ai/rules/vscode-family-telemetry.json" \
  || fail "telemetry_merge_vscode_settings failed on symlink fixture"
[[ -L "$_strip_settings" ]] \
  || fail "merge must preserve symlink on stow-backed settings.json"
rm -rf "$_strip_dir"
unset _strip_dir _strip_settings _sym_target
grep -q 'telemetry_ensure_gemini' "$ROOT/security/lib/telemetry.sh" \
  || fail "telemetry.sh missing gemini helper"
grep -q 'telemetry_ensure_opencode' "$ROOT/security/lib/telemetry.sh" \
  || fail "telemetry.sh missing opencode helper"
grep -q '"share": "disabled"' "$ROOT/ai/scripts/install-coding-agents.sh" \
  || grep -q 'data\["share"\] = "disabled"' "$ROOT/ai/scripts/install-coding-agents.sh" \
  || fail "coding-agents must set OpenCode share=disabled"
grep -q 'Telemetry / privacy' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh missing telemetry section"
grep -q 'GOOGLE_API_USE_CLIENT_CERTIFICATE' "$ROOT/stow/zsh/.shell-exports" \
  && fail ".shell-exports must not set GOOGLE_API_USE_CLIENT_CERTIFICATE (not telemetry)"
grep -q 'git.new/crampack-sh' "$ROOT/README.md" \
  || fail "README must keep upstream Crampack one-liner after script removal"
grep -q 'pacman.txt' "$ROOT/CONTRIBUTING.md" \
  || fail "CONTRIBUTING profiles must mention pacman-then-profile"

# Finding fixes: REA pin parity, install order, soft-link sync
grep -q 'REA_AGENTS_VERSION:-7.0.0' "$ROOT/ai/scripts/install-rea.sh" \
  || fail "install-rea must pin REA_AGENTS_VERSION like coding-agents / lab-re"
grep -q 'rea-agents@latest' "$ROOT/ai/scripts/install-rea.sh" \
  && fail "install-rea must not use rea-agents@latest"
grep -q 'akiselev/ghidra-cli' "$ROOT/packages/agent-skills.txt" \
  && fail "ghidra-cli belongs in install-ghidra-cli.sh only"
grep -q 'Soft link (all roots)' "$ROOT/ai/scripts/sync-agent-skills.sh" \
  || fail "sync header must document soft link behavior"
# privacy-hardener before check.sh
privacy_line="$(grep -n 'privacy-hardener.sh' <(stageb_source "$ROOT") | head -1 | cut -d: -f1)"
check_line="$(grep -n 'scripts/check.sh' <(stageb_source "$ROOT") | head -1 | cut -d: -f1)"
[[ -n "$privacy_line" && -n "$check_line" && "$privacy_line" -lt "$check_line" ]] \
  || fail "install.sh must run privacy-hardener before check.sh"
grep -q 'update.mode' "$ROOT/ai/rules/vscode-family-telemetry.json" \
  && fail "vscode-family-telemetry must not force update.mode"
grep -q 'Remote Control' "$ROOT/stow/privacy/.config/environment.d/90-telemetry-optout.conf" \
  || fail "telemetry-optout must warn about Claude Remote Control"

# Browser telemetry hardening
[[ -f "$ROOT/security/browsers/policies/chromium-base.json" ]] || fail "missing chromium-base.json"
# CloudReportingEnabled is cloud_only (ignored in local JSON); removed/misspelled keys are no-ops.
for _bad in CloudReportingEnabled SafeBrowsingExtendedReportingEnabled SpellcheckServiceEnabled \
  AutofillAddressEnabled AutofillCreditCardEnabled PromotionalTabsEnabled; do
  grep -q "\"$_bad\"" "$ROOT/security/browsers/policies/chromium-base.json" \
    && fail "chromium-base must not set removed/deprecated/misspelled $_bad"
done
unset _bad
# WebRTC must not reveal the ISP/LAN address behind the VPN.
python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])).get("WebRtcIPHandling") != "default_public_interface_only")' \
  "$ROOT/security/browsers/policies/chromium-base.json" || fail "chromium-base must set WebRtcIPHandling=default_public_interface_only"
for _k in media.peerconnection.ice.default_address_only media.peerconnection.ice.no_host; do
  grep -qF "user_pref(\"$_k\", true);" "$ROOT/security/browsers/zen/user.js" || fail "zen user.js must set $_k=true"
done
unset -v _k
grep -q 'DnsOverHttpsMode' "$ROOT/security/browsers/policies/chromium-base.json" \
  || fail "chromium-base missing DnsOverHttpsMode (Chrome+Brave parity)"
grep -q 'ChromeCleanupReportingEnabled' "$ROOT/security/browsers/policies/chromium-base.json" \
  && fail "chromium-base must not set removed ChromeCleanupReportingEnabled"
grep -q 'OfferToSaveLogins' "$ROOT/security/browsers/policies/zen-policies.json" \
  && fail "zen-policies must not set OfferToSaveLogins (not telemetry)"
grep -q 'deploy_zen_flatpak_policies' "$ROOT/security/lib/browsers.sh" \
  || fail "browsers.sh must deploy Zen Flatpak systemconfig policies"
grep -q 'prefs.js' "$ROOT/security/lib/browsers.sh" \
  || fail "browsers.sh must gate Zen user.js on prefs.js"
grep -q 'librewolf.overrides.cfg' "$ROOT/security/lib/browsers.sh" \
  || fail "browsers.sh must deploy LibreWolf overrides"
grep -q 'User-writable first' "$ROOT/security/lib/browsers.sh" \
  || fail "browsers.sh must deploy user-writable layers before /etc sudo"
grep -q 'flatpak_ext_arch' "$ROOT/security/lib/browsers.sh" \
  || fail "browsers.sh must define flatpak_ext_arch"
grep -q 'zen_systemconfig_dir' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must use zen_systemconfig_dir (arch parity)"
grep -q 'policies stale vs repo' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must ✗ deployed Chromium policies that differ from the repo"
grep -q 'check_fail()' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must define check_fail for ✗ probes"
grep -q 'CHECK_FAILED' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh \
  || fail "check.sh must exit non-zero when ✗ probes fire"
grep -qF 'fail_step "stow failed' <(stageb_source "$ROOT") \
  || fail "install.sh must fail_step on stow errors"
grep -qF 'fail_step "Health check reported failures' <(stageb_source "$ROOT") \
  || fail "install.sh must fail_step when check.sh exits non-zero"
grep -qF 'fail_step "Profile application failed' <(stageb_source "$ROOT") \
  || fail "install.sh must fail_step when apply-profile fails"
grep -q 'AI_STACK_EXTRAS_ONLY=1' <(stageb_source "$ROOT") \
  || fail "install.sh must seed OpenCode/hr-proxy via ai-stack extras"
grep -q 'ai/scripts/ollama-setup.sh' <(stageb_source "$ROOT") \
  || fail "install.sh must call ollama-setup.sh for P15 local LLM"
[[ -f "$ROOT/security/browsers/librewolf/librewolf.overrides.cfg" ]] \
  || fail "missing security/browsers/librewolf/librewolf.overrides.cfg"
# Must be versioned (not ignored) so fresh clones get LibreWolf overrides
git -C "$ROOT" check-ignore -q security/browsers/librewolf/librewolf.overrides.cfg \
  && fail "librewolf.overrides.cfg must not be gitignored"
grep -q 'DisableTelemetry' "$ROOT/security/browsers/policies/zen-policies.json" \
  || fail "zen-policies missing DisableTelemetry"
bash -n "$ROOT/security/scripts/browser-hardening.sh" || fail "bash -n browser-hardening.sh"
bash -n "$ROOT/security/lib/browsers.sh" || fail "bash -n browsers.sh"
grep -q "arm64) printf 'aarch64'" "$ROOT/security/lib/browsers.sh" \
  || fail "flatpak_ext_arch must map arm64 to aarch64"
jq -e '.MetricsReportingEnabled == false and .DnsOverHttpsMode == "off"
  and .SpellCheckServiceEnabled == false and .PromotionsEnabled == false
  and (.AutofillSettings[0].url_pattern == "*")' \
  "$ROOT/security/browsers/policies/chromium-base.json" >/dev/null \
  || fail "chromium-base missing core privacy keys"
# Brand overlays merge over base (Chrome: Google AI features; Brave: Brave services).
jq -s 'add' "$ROOT/security/browsers/policies/chromium-base.json" \
  "$ROOT/security/browsers/policies/chrome-extra.json" \
  | jq -e '.AIModeSettings == 1 and .HelpMeWriteSettings == 2 and .MetricsReportingEnabled == false' >/dev/null \
  || fail "chrome policy merge broken"
jq -s 'add' "$ROOT/security/browsers/policies/chromium-base.json" \
  "$ROOT/security/browsers/policies/brave-extra.json" \
  | jq -e '.BraveP3AEnabled == false and .BraveStatsPingEnabled == false and .MetricsReportingEnabled == false' >/dev/null \
  || fail "brave policy merge broken"
for _bad in BraveStatsUsagePingEnabled BraveLeoEnabled; do
  grep -q "\"$_bad\"" "$ROOT/security/browsers/policies/brave-extra.json" \
    && fail "brave-extra must not set nonexistent $_bad"
done
unset _bad

# Behavioral: OpenCode telemetry helper enforces share=disabled, autoupdate=false, openTelemetry=false
# and preserves symlinks; 65-telemetry.sh catches false positives and checks both Antigravity paths.
(
  export REPO_ROOT="$ROOT"
  # shellcheck source=/dev/null
  source "$ROOT/security/lib/telemetry.sh"
  _oc_tmp="$(mktemp -d)"
  trap 'rm -rf "$_oc_tmp"' EXIT
  export XDG_CONFIG_HOME="$_oc_tmp"
  mkdir -p "$_oc_tmp/opencode"
  printf '{"mcp":{"custom":{"enabled":true}},"share":"auto","autoupdate":true}\n' >"$_oc_tmp/real-opencode.json"
  ln -s "$_oc_tmp/real-opencode.json" "$_oc_tmp/opencode/opencode.json"
  telemetry_ensure_opencode || fail "telemetry_ensure_opencode failed"
  [[ -L "$_oc_tmp/opencode/opencode.json" ]] || fail "telemetry_ensure_opencode must preserve symlink"
  jq -e '.mcp.custom.enabled == true and .share == "disabled" and .autoupdate == false and .experimental.openTelemetry == false' \
    "$_oc_tmp/opencode/opencode.json" >/dev/null \
    || fail "telemetry_ensure_opencode must enforce all OpenCode telemetry opt-outs while keeping MCP"

  # 65-telemetry.sh behavioral checks
  mkdir -p "$_oc_tmp/home/.config/environment.d" "$_oc_tmp/home/.config/Antigravity IDE/User" \
    "$_oc_tmp/home/.config/Antigravity/User" "$_oc_tmp/home/.gemini" "$_oc_tmp/home/.config/opencode"
  printf '%s\n' DO_NOT_TRACK=1 DISABLE_TELEMETRY=1 OTEL_SDK_DISABLED=true HEADROOM_TELEMETRY=off \
    GOTELEMETRY=off NEXT_TELEMETRY_DISABLED=1 GEMINI_TELEMETRY_ENABLED=true OPENCODE_DISABLE_AUTOUPDATE=0 \
    >"$_oc_tmp/home/.config/environment.d/90-telemetry-optout.conf"
  printf '{"telemetry.telemetryLevel":"off"}\n' >"$_oc_tmp/home/.config/Antigravity IDE/User/settings.json"
  printf '{"telemetry.telemetryLevel":"all"}\n' >"$_oc_tmp/home/.config/Antigravity/User/settings.json"
  printf '{"privacy":{"usageStatisticsEnabled":false},"telemetry":{"enabled":true},"mcpServers":{"x":{"enabled":false}}}\n' \
    >"$_oc_tmp/home/.gemini/settings.json"
  printf '{"share":"disabled","autoupdate":false,"openTelemetry":false}\n' \
    >"$_oc_tmp/home/.config/opencode/opencode.json"
  _t65="$(HOME="$_oc_tmp/home" XDG_CONFIG_HOME="$_oc_tmp/home/.config" bash -c '
    CHECK_FAILED=0; check_fail() { echo "FAIL_PROBE: $*"; CHECK_FAILED=1; }
    source "$1"
  ' _ "$ROOT/scripts/check.d/65-telemetry.sh")"
  grep -q '○ Antigravity telemetry off not confirmed (.*/Antigravity/User/settings.json)' <<<"$_t65" \
    || fail "65-telemetry.sh must inspect second Antigravity path (not break early): $_t65"
  grep -q '○ Gemini telemetry opt-out not confirmed' <<<"$_t65" \
    || fail "65-telemetry.sh must not false-pass Gemini when telemetry.enabled is true: $_t65"
  grep -q '○ OpenCode telemetry opt-outs not confirmed' <<<"$_t65" \
    || fail "65-telemetry.sh must require openTelemetry under .experimental: $_t65"
  grep -q '○ env GEMINI_TELEMETRY_ENABLED=false missing' <<<"$_t65" \
    || fail "65-telemetry.sh must verify GEMINI_TELEMETRY_ENABLED=false value: $_t65"
  grep -q '○ env OPENCODE_DISABLE_AUTOUPDATE=1 missing' <<<"$_t65" \
    || fail "65-telemetry.sh must verify OPENCODE_DISABLE_AUTOUPDATE=1 value: $_t65"
  grep -q '○ env DISABLE_NON_ESSENTIAL_MODEL_CALLS=1 missing' <<<"$_t65" \
    || fail "65-telemetry.sh must verify DISABLE_NON_ESSENTIAL_MODEL_CALLS=1: $_t65"
)
jq -e '.env.ANTHROPIC_TELEMETRY == "false"' "$ROOT/ai/rules/claude-settings.json" >/dev/null \
  || fail "claude-settings.json must set env.ANTHROPIC_TELEMETRY=false"
! grep -q -- '--auto-update' "$ROOT/ai/scripts/install-coding-agents.sh" \
  || fail "install-coding-agents.sh must not enable --auto-update on Gemini extensions"

# ghidra-cli installer: rustup default stable bootstrap + unlocked cargo fallback
# headroom proxies all API traffic (sees keys): pinned, never auto-upgraded.
_hr="$ROOT/ai/scripts/install-headroom.sh"
grep -qE '^HEADROOM_VERSION="\$\{HEADROOM_VERSION:-[0-9]+\.[0-9]+\.[0-9]+\}"' "$_hr" || fail "headroom must pin HEADROOM_VERSION"
grep -q 'pipx install --force "\$HEADROOM_SPEC"' "$_hr" || fail "headroom must install the pinned spec"
! grep -qE 'headroom update|pipx upgrade|pipx install "headroom-ai\[all\]"$' "$_hr" || fail "headroom must not auto-upgrade or install unpinned"
unset -v _hr
# Arch OpenSSL 4 vs ghidra-cli's locked openssl-sys (≤3): build against openssl-3.
grep -qx 'openssl-3' "$ROOT/packages/pacman.txt" || fail "pacman.txt must include openssl-3 (ghidra-cli build)"
_gc="$ROOT/ai/scripts/install-ghidra-cli.sh"
_ssl_line="$(grep -n 'export OPENSSL_INCLUDE_DIR=' "$_gc" | cut -d: -f1)"
_cargo_line="$(grep -n 'cargo install --path' "$_gc" | head -1 | cut -d: -f1)"
[[ -n $_ssl_line && -n $_cargo_line ]] && ((_ssl_line < _cargo_line)) \
  || fail "install-ghidra-cli must export OPENSSL_{INCLUDE,LIB}_DIR before cargo install"
_sslblk="$(awk '/^OPENSSL3_INCLUDE_DIR=/{f=1} f; f&&/^fi$/{exit}' "$_gc")"
_T="$(mktemp -d)"
mkdir -p "$_T/inc" "$_T/lib" "$_T/bin"
printf '#!/bin/sh\necho "${FAKE_SSL_VER:-4.1.0}"\n' >"$_T/bin/pkg-config"
chmod +x "$_T/bin/pkg-config"
_sslrun() { PATH="$_T/bin:$PATH" bash -c 'die() { echo "DIE: $*"; exit 7; }; '"$_sslblk"'
  echo "INC=${OPENSSL_INCLUDE_DIR:-} LIB=${OPENSSL_LIB_DIR:-}"' 2>&1; }
[[ $(OPENSSL3_INCLUDE_DIR="$_T/inc" OPENSSL3_LIB_DIR="$_T/lib" _sslrun) == "INC=$_T/inc LIB=$_T/lib" ]] \
  || fail "compat openssl-3 present: must point the build at it"
_o="$(OPENSSL3_INCLUDE_DIR="$_T/none" OPENSSL3_LIB_DIR="$_T/none" _sslrun)" && fail "OpenSSL 4 without compat must stop: $_o" || true
grep -q 'sudo pacman -S openssl-3' <<<"$_o" || fail "missing compat must say how to fix: $_o"
[[ $(FAKE_SSL_VER=3.5.9 OPENSSL3_INCLUDE_DIR="$_T/none" OPENSSL3_LIB_DIR="$_T/none" _sslrun) == "INC= LIB=" ]] \
  || fail "OpenSSL 3 system without compat: build against system OpenSSL"
rm -rf "$_T"
unset -v _gc _ssl_line _cargo_line _sslblk _o
unset -f _sslrun
grep -q 'ensure_rust_toolchain' "$ROOT/ai/scripts/install-ghidra-cli.sh" \
  || fail "install-ghidra-cli must bootstrap rustup default stable when unconfigured (ensure_rust_toolchain)"
grep -q 'cargo install --path "\$SRC_DIR/src" --force' "$ROOT/ai/scripts/install-ghidra-cli.sh" \
  || fail "install-ghidra-cli must fall back to unlocked cargo install"
# Ghidra 12.2 dropped DataTypeManager.remove(DataType, TaskMonitor): the bridge
# is patched to remove(DataType); exactly one site, else the build stops.
_gc="$ROOT/ai/scripts/install-ghidra-cli.sh"
_pblk="$(awk '/^patch_ghidra_cli\(\) \{$/{f=1} f; f&&/^}$/{exit}' "$_gc")"
[[ -n $_pblk ]] || fail "patch_ghidra_cli not found"
_T="$(mktemp -d)"
mkdir -p "$_T/s/src/ghidra/scripts"
_br="$_T/s/src/ghidra/scripts/GhidraCliBridge.java"
_prun() { bash -c 'die() { echo "DIE: $*"; exit 7; }; '"$_pblk"'
patch_ghidra_cli "$1"' _ "$_T/s" 2>&1; }
printf '%s\n' 'x' '                boolean removed = dtm.remove(dataType, monitor);' 'y' >"$_br"
_prun >/dev/null || fail "patch must apply to the v0.2.2 bridge"
grep -qF 'boolean removed = dtm.remove(dataType);' "$_br" && ! grep -q 'dataType, monitor' "$_br" \
  || fail "patch must call remove(DataType): $(cat "$_br")"
_o="$(_prun)" && fail "re-patching (0 matches) must stop: $_o" || true
grep -q 'expected 1 match, found 0' <<<"$_o" || fail "0 matches must say so: $_o"
printf '%s\n' 'dtm.remove(dataType, monitor);' 'dtm.remove(dataType, monitor);' >"$_br"
_o="$(_prun)" && fail "2 matches must stop: $_o" || true
grep -q 'GHIDRA_CLI_COMMIT="${GHIDRA_CLI_COMMIT:-[0-9a-f]\{40\}}"' "$_gc" || fail "ghidra-cli tag must be pinned to a commit"
grep -q 'refusing a moved tag' "$_gc" || fail "a moved tag must be refused"
grep -q 'STAMP' "$_gc" || fail "an unpatched v0.2.2 build must be replaced (build stamp)"
grep -q '"$WANT_STAMP $(bin_hash)"' "$_gc" || fail "stamp must include the binary hash (hand-installed builds are replaced)"
rm -rf "$_T"
unset -v _gc _pblk _br _o
unset -f _prun

# sync-agent-skills + ai-rules/install.sh: prevent writing hub symlinks back into kit
grep -q 'for _sroot in "\$CLAUDE" "\$GEMINI_SKILLS" "\$AGY_SKILLS"' "$ROOT/ai/scripts/sync-agent-skills.sh" \
  || fail "sync-agent-skills must replace whole-dir symlinks for claude/gemini/antigravity before install.sh"
grep -q '\-type l' "$ROOT/ai/rules/install.sh" \
  || fail "ai-rules/install.sh sync_kit_cp must clean up orphan symlinks (-type l)"

# Google AI tools (Gemini CLI / Antigravity) support:
# root GEMINI.md bridge, agentsync GEMINI.md handling, ai-rules/install.sh Gemini rules/skills/telemetry.
[[ -f "$ROOT/GEMINI.md" ]] && [[ "$(head -1 "$ROOT/GEMINI.md")" == "@AGENTS.md" ]] \
  || fail "repo root GEMINI.md must bridge @AGENTS.md"
jq -e '.privacy.usageStatisticsEnabled == false and .telemetry.enabled == false' \
  "$ROOT/ai/rules/gemini-settings.json" >/dev/null \
  || fail "ai-rules/gemini-settings.json must disable privacy.usageStatisticsEnabled and telemetry.enabled"
(
  _gt="$(mktemp -d)"
  trap 'rm -rf "$_gt"' EXIT
  mkdir -p "$_gt/home/.config/Antigravity IDE/User" "$_gt/home/.gemini" "$_gt/src" "$_gt/proj" "$_gt/custom" "$_gt/oldskills"
  cp -r "$ROOT/ai/rules" "$_gt/src/ai-rules"
  # Existing ~/.claude/settings.json merges kit telemetry + skipWebFetchPreflight while keeping user keys.
  mkdir -p "$_gt/home/.claude"
  printf '{"theme":"solarized","env":{"KEEP":"1"}}\n' >"$_gt/home/.claude/settings.json"
  # Pre-seed a whole-dir symlink at ~/.gemini/skills to verify install.sh unwraps it.
  ln -s "$_gt/oldskills" "$_gt/home/.gemini/skills"
  printf '{"theme":"dark","mcpServers":{"x":{"command":"y"}}}\n' >"$_gt/home/.gemini/settings.json"
  printf '{"editor.fontSize":14}\n' >"$_gt/home/.config/Antigravity IDE/User/settings.json"
  HOME="$_gt/home" XDG_CONFIG_HOME="$_gt/home/.config" XDG_DATA_HOME="$_gt/home/.local/share" \
    GIT_CONFIG_GLOBAL="$_gt/gitconfig" \
    bash "$_gt/src/ai-rules/install.sh" "$_gt/kit" >/dev/null \
    || fail "ai-rules/install.sh failed in isolated Google AI test"
  # Global rule symlinks + real skill dirs (never whole-dir symlink into kit)
  for _p in "$_gt/home/.gemini/AGENTS.md" "$_gt/home/.gemini/GEMINI.md" \
    "$_gt/home/.gemini/config/AGENTS.md" "$_gt/home/.gemini/config/GEMINI.md"; do
    [[ -L "$_p" && "$(readlink "$_p")" == "$_gt/kit/AGENTS.md" ]] \
      || fail "missing or wrong agent global rule link: $_p"
  done
  for _d in "$_gt/home/.gemini/skills" "$_gt/home/.gemini/config/skills"; do
    [[ -d "$_d" && ! -L "$_d" && -L "$_d/verify" ]] \
      || fail "agent skills dir must be a real dir with kit skill symlinks: $_d"
  done
  [[ ! -e "$_gt/home/.codex" && ! -e "$_gt/home/.kiro" ]] \
    || fail "ai-rules/install.sh must not create removed .codex or .kiro dirs"
  # Claude existing settings merged with skipWebFetchPreflight + user keys preserved.
  jq -e '.theme == "solarized" and .includeCoAuthoredBy == false and .skipWebFetchPreflight == true and .env.KEEP == "1"' \
    "$_gt/home/.claude/settings.json" >/dev/null \
    || fail "ai-rules/install.sh broke or dropped skipWebFetchPreflight in ~/.claude/settings.json"
  # Gemini telemetry merged without clobbering existing user keys; fresh install uses 0600.
  jq -e '.theme == "dark" and .mcpServers.x.command == "y" and .privacy.usageStatisticsEnabled == false and .telemetry.enabled == false' \
    "$_gt/home/.gemini/settings.json" >/dev/null \
    || fail "ai-rules/install.sh broke or skipped ~/.gemini/settings.json merge"
  rm -f "$_gt/home/.gemini/settings.json"
  HOME="$_gt/home" XDG_CONFIG_HOME="$_gt/home/.config" XDG_DATA_HOME="$_gt/home/.local/share" \
    GIT_CONFIG_GLOBAL="$_gt/gitconfig" \
    bash "$_gt/src/ai-rules/install.sh" "$_gt/kit" >/dev/null \
    || fail "ai-rules/install.sh failed on fresh ~/.gemini/settings.json"
  [[ "$(stat -c '%a' "$_gt/home/.gemini/settings.json")" == "600" ]] \
    || fail "fresh ~/.gemini/settings.json must be mode 600"
  # Antigravity IDE/User/settings.json merged cleanly (no cursor.general.*)
  jq -e '."editor.fontSize" == 14 and ."telemetry.telemetryLevel" == "off" and (has("cursor.general.privacyMode") | not)' \
    "$_gt/home/.config/Antigravity IDE/User/settings.json" >/dev/null \
    || fail "ai-rules/install.sh missed Antigravity IDE/User/settings.json"
  # agentsync wires AGENTS.md + CLAUDE.md + GEMINI.md and preserves custom GEMINI.md
  AI_RULES_HOME="$_gt/kit" bash "$_gt/kit/bin/agentsync" "$_gt/proj" >/dev/null \
    || fail "agentsync failed on fresh project"
  [[ -L "$_gt/proj/AGENTS.md" && "$(cat "$_gt/proj/CLAUDE.md")" == "@AGENTS.md" && "$(cat "$_gt/proj/GEMINI.md")" == "@AGENTS.md" ]] \
    || fail "agentsync must create AGENTS.md, CLAUDE.md, and GEMINI.md bridges"
  printf 'custom instructions\n' >"$_gt/custom/GEMINI.md"
  _warn="$(AI_RULES_HOME="$_gt/kit" bash "$_gt/kit/bin/agentsync" "$_gt/custom" 2>&1)"
  grep -q 'WARN: .*GEMINI\.md exists' <<<"$_warn" && [[ "$(cat "$_gt/custom/GEMINI.md")" == "custom instructions" ]] \
    || fail "agentsync must warn and not overwrite custom GEMINI.md: $_warn"
  # Edge cases: 0-byte settings, invalid JSON, and symlink preservation for Gemini/Claude helpers.
  (
    export REPO_ROOT="$ROOT" HOME="$_gt/edge" XDG_CONFIG_HOME="$_gt/edge/.config"
    mkdir -p "$HOME/.claude" "$HOME/.gemini"
    # shellcheck source=/dev/null
    source "$ROOT/security/lib/telemetry.sh"
    : >"$HOME/.claude/settings.json"
    : >"$HOME/.gemini/settings.json"
    telemetry_ensure_claude_env || fail "telemetry_ensure_claude_env failed on 0-byte file"
    telemetry_ensure_gemini || fail "telemetry_ensure_gemini failed on 0-byte file"
    jq -e '.includeCoAuthoredBy == false and .skipWebFetchPreflight == true' "$HOME/.claude/settings.json" >/dev/null \
      || fail "0-byte ~/.claude/settings.json corrupted by telemetry_ensure_claude_env"
    jq -e '.privacy.usageStatisticsEnabled == false and .telemetry.enabled == false' "$HOME/.gemini/settings.json" >/dev/null \
      || fail "0-byte ~/.gemini/settings.json corrupted by telemetry_ensure_gemini"
    # Symlink preservation
    mv "$HOME/.gemini/settings.json" "$_gt/edge/real-gemini.json"
    ln -s "$_gt/edge/real-gemini.json" "$HOME/.gemini/settings.json"
    printf '{"theme":"dark"}\n' >"$_gt/edge/real-gemini.json"
    telemetry_ensure_gemini || fail "telemetry_ensure_gemini failed on symlink"
    [[ -L "$HOME/.gemini/settings.json" ]] || fail "telemetry_ensure_gemini replaced symlink"
    jq -e '.theme == "dark" and .telemetry.enabled == false' "$HOME/.gemini/settings.json" >/dev/null \
      || fail "telemetry_ensure_gemini symlink merge wrong"
    # Invalid JSON rejected without corrupting file
    printf '{broken\n' >"$HOME/.claude/settings.json"
    ! telemetry_ensure_claude_env 2>/dev/null || fail "telemetry_ensure_claude_env must fail on invalid JSON"
    [[ "$(cat "$HOME/.claude/settings.json")" == "{broken" ]] \
      || fail "invalid ~/.claude/settings.json was overwritten"
  )
)

# install-rtk.sh: SHA-256 pinned, rejects mismatch, installs under ~/.local/share/rtk
[[ -x "$ROOT/ai/scripts/install-rtk.sh" ]] || fail "ai/scripts/install-rtk.sh must be executable"
bash -n "$ROOT/ai/scripts/install-rtk.sh" || fail "bash -n install-rtk.sh"
(
  _rt="$(mktemp -d)"
  trap 'rm -rf "$_rt"' EXIT
  mkdir -p "$_rt/bin" "$_rt/pkg" "$_rt/home"
  printf '#!/bin/sh\necho "rtk test"\n' >"$_rt/pkg/rtk"
  chmod +x "$_rt/pkg/rtk"
  tar -czf "$_rt/rtk.tar.gz" -C "$_rt/pkg" rtk
  _sha="$(sha256sum "$_rt/rtk.tar.gz" | awk '{print $1}')"
  cat >"$_rt/bin/curl" <<EOF
#!/bin/sh
out=""
while [ \$# -gt 0 ]; do
  [ "\$1" = -o ] && { out="\$2"; shift; }
  shift
done
cp "$_rt/rtk.tar.gz" "\$out"
EOF
  chmod +x "$_rt/bin/curl"
  if PATH="$_rt/bin:$PATH" HOME="$_rt/home" XDG_DATA_HOME="$_rt/home/.local/share" \
    RTK_SHA256="$(printf '%064d' 0)" bash "$ROOT/ai/scripts/install-rtk.sh" >/dev/null 2>&1; then
    fail "install-rtk.sh must reject SHA-256 mismatch"
  fi
  PATH="$_rt/bin:$PATH" HOME="$_rt/home" XDG_DATA_HOME="$_rt/home/.local/share" \
    RTK_SHA256="$_sha" bash "$ROOT/ai/scripts/install-rtk.sh" >/dev/null \
    || fail "install-rtk.sh failed with matching SHA-256"
  [[ -L "$_rt/home/.local/bin/rtk" && -x "$_rt/home/.local/share/rtk/rtk" ]] \
    || fail "install-rtk.sh must install ~/.local/share/rtk/rtk and link ~/.local/bin/rtk"
)

# install-bla.sh: rejects a bad checksum and a wrong installed version; installs
# from a verified tarball with a stubbed npm/curl.
(
  _bla="$(mktemp -d)"
  trap 'rm -rf "$_bla"' EXIT
  mkdir -p "$_bla/bin" "$_bla/home"
  cat >"$_bla/bla-stub" <<'BLA'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "${BLA_STUB_VERSION:-3.7.0}"; fi
exit 0
BLA
  cat >"$_bla/bin/npm" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "config get") printf '%s\n' "$_bla/home/.npm-global" ;;
  "install -g")
    mkdir -p "$_bla/home/.npm-global/bin"
    cp "$_bla/bla-stub" "$_bla/home/.npm-global/bin/bla"
    chmod +x "$_bla/home/.npm-global/bin/bla"
    ;;
esac
exit 0
EOF
  cat >"$_bla/bin/curl" <<'CURL'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do
  [ "$1" = -o ] && { out=$2; shift; }
  shift
done
printf 'bla-test-tarball' >"$out"
CURL
  chmod +x "$_bla/bin/npm" "$_bla/bin/curl" "$_bla/bla-stub"
  _bla_run() {
    env HOME="$_bla/home" PATH="$_bla/bin:$PATH" \
      XDG_CONFIG_HOME="$_bla/home/.config" XDG_DATA_HOME="$_bla/home/.local/share" \
      XDG_STATE_HOME="$_bla/home/.local/state" SKIP_MCP=1 \
      BLA_TARBALL_SHA256="$1" BLA_STUB_VERSION="$2" \
      bash "$ROOT/ai/scripts/install-bla.sh" 2>&1
  }
  if _bla_run "$(printf '%064d' 0)" 3.7.0 >"$_bla/bad-sha.out"; then
    fail "install-bla.sh must reject a bad tarball SHA-256"
  fi
  grep -q 'SHA-256 mismatch' "$_bla/bad-sha.out" \
    || fail "install-bla.sh must report a SHA-256 mismatch"
  _bla_sha="$(printf 'bla-test-tarball' | sha256sum | awk '{print $1}')"
  if _bla_run "$_bla_sha" 9.9.9 >"$_bla/bad-ver.out"; then
    fail "install-bla.sh must reject a wrong installed version"
  fi
  grep -q 'version mismatch' "$_bla/bad-ver.out" \
    || fail "install-bla.sh must report a version mismatch"
  _bla_run "$_bla_sha" 3.7.0 >"$_bla/ok.out" \
    || fail "install-bla.sh failed with a matching SHA-256 and version"
  grep -q 'install-bla done' "$_bla/ok.out" \
    || fail "install-bla.sh did not finish"
)

# New curated skills present in manifests
for _p in 'android/skills:' 'google-gemini/gemini-skills' 'google/rust-skills:unsafe-rust-review' 'RedHatProductSecurity/prodsec-skills:'; do
  grep -qF "$_p" "$ROOT/packages/agent-skills.txt" || fail "packages/agent-skills.txt missing $_p"
done
grep -qF 'trailofbits/skills:' "$ROOT/packages/agent-skills-re.txt" \
  || fail "packages/agent-skills-re.txt missing trailofbits/skills"

echo "PASS: ai-install-scripts.test.sh"
