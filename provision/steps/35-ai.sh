# shellcheck shell=bash
# provision/steps/35-ai.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

if section_on ai; then
  # 3.5 Kit skills first (creates ~/.claude, ~/.cursor, … that Headroom merges into)
  if [ -f "ai/scripts/sync-agent-skills.sh" ]; then
    run_step "Agent skills pre-sync" bash ai/scripts/sync-agent-skills.sh
  fi

  # 3.5a Headroom (Claude / Cursor context proxy — optional, pipx user-local)
  if [ -f "ai/scripts/headroom-setup.sh" ]; then
    run_step "Headroom setup" bash ai/scripts/headroom-setup.sh
  fi

  # 3.5b OpenCode CLI + MCP config (before caveman so opencode is detected)
  if [ -f "ai/scripts/install-coding-agents.sh" ]; then
    if need_cmd npm "OpenCode" "$NODE_SRC"; then
      run_step "Coding agents" env SKIP_CAVEMAN_OPENCODE=1 bash ai/scripts/install-coding-agents.sh
    fi
  fi

  # 3.5c Caveman (terse voice + ultracave/megacave; pinned installer + SHA-256)
  if [ -f "ai/scripts/install-caveman.sh" ]; then
    if need_cmd npm "Caveman" "$NODE_SRC"; then
      run_step "Caveman install" env SKIP_SKILL_SYNC=1 bash ai/scripts/install-caveman.sh
    fi
  fi

  # 3.5c1 Ponytail (lazy senior dev mode; pinned tag + skills/hooks/plugins)
  if [ -f "ai/scripts/install-ponytail.sh" ]; then
    if need_cmd node "Ponytail" "$NODE_SRC"; then
      run_step "Ponytail install" env SKIP_SKILL_SYNC=1 bash ai/scripts/install-ponytail.sh
    fi
  fi

  # 3.5d Android UI skills (Compose anti-slop + Material 3; pinned refs)
  if [ -f "ai/scripts/install-android-ui-skills.sh" ]; then
    if need_cmd npx "Android UI skills" "$NODE_SRC"; then
      run_step "Android UI skills" env SKIP_SKILL_SYNC=1 bash ai/scripts/install-android-ui-skills.sh
    fi
  fi

  # 3.5e ghidra-cli (optional Rust bridge; needs pacman ghidra + rust/cargo)
  if [ -f "ai/scripts/install-ghidra-cli.sh" ]; then
    if [[ ${MINIMAL_PACKAGES:-0} == 1 || ${SKIP_RE_TOOLS:-0} == 1 ]]; then
      echo "Skipping ghidra-cli (MINIMAL_PACKAGES/SKIP_RE_TOOLS)."
    elif pacman -Q ghidra >/dev/null 2>&1; then
      run_step "ghidra-cli install" bash ai/scripts/install-ghidra-cli.sh
    else
      fail_step "ghidra-cli not installed: pacman package ghidra missing (packages/pacman.txt)"
    fi
  fi

  # 3.5f REA backends live in lab-re (JDK21/Ghidra/jadx). Host install-rea is
  # optional only (needs host JDK>=21); prefer: lab-re --check && lab-re

  # 3.5f1 Obscura headless browser + MCP (OpenCode/Cursor/Claude)
  if [ -f "ai/scripts/install-obscura.sh" ]; then
    run_step "Obscura install" bash ai/scripts/install-obscura.sh
  fi

  # 3.5f2 RE agent skills (leanrea, reverse-engineering, android-RE, ghidra-iterative-re)
  if [ -f "ai/scripts/install-re-skills.sh" ]; then
    if need_cmd npx "RE skills" "$NODE_SRC"; then
      run_step "RE skills" env SKIP_SKILL_SYNC=1 bash ai/scripts/install-re-skills.sh
    fi
  fi

  # 3.5g Third-party skill packs (cloudflare, emil, vercel, … — packages/agent-skills.txt)
  if [ -f "ai/scripts/install-ecosystem-skills.sh" ]; then
    if need_cmd npx "Ecosystem skills" "$NODE_SRC"; then
      run_step "Ecosystem skills" env SKIP_SKILL_SYNC=1 bash ai/scripts/install-ecosystem-skills.sh
    fi
  fi

  # 3.5h Hub mirror after AI installers (→ Claude/Cursor/OpenCode/Gemini/Antigravity)
  if [ -f "ai/scripts/sync-agent-skills.sh" ]; then
    run_step "Agent skills post-sync" bash ai/scripts/sync-agent-skills.sh
  fi

  # 3.5i Caveman OpenCode plugin (after hub sync; coding-agents skipped this in 3.5b)
  if [ -f "ai/scripts/install-coding-agents.sh" ] && command -v npm >/dev/null 2>&1; then
    if [ -d "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" ]; then
      run_step "Caveman OpenCode plugin" env ONLY_CAVEMAN_OPENCODE=1 bash ai/scripts/install-coding-agents.sh
    fi
  fi

  # 3.5j AI stack extras (P15 OpenCode↔ollama, hr-proxy unit).
  # Cores (Headroom / coding-agents / Caveman / Ponytail) already ran above.
  if [ -f "ai/scripts/ai-stack-setup.sh" ]; then
    run_step "AI stack extras" env AI_STACK_EXTRAS_ONLY=1 bash ai/scripts/ai-stack-setup.sh
  fi

  # 3.5k Local LLM on P15 (ollama-cuda + qwen pulls; no-op on other hosts).
  # Opt out: SKIP_OLLAMA=1 ./install.sh
  if [ "${SKIP_OLLAMA:-0}" != 1 ] && [ -f "ai/scripts/ollama-setup.sh" ]; then
    run_step "ollama setup" bash ai/scripts/ollama-setup.sh
  fi
fi
