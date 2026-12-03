# shellcheck shell=bash
# provision/steps/23-node.sh — Stage B step, sourced by install.sh in file order
# (shares its helpers and globals; runs from the repo root).

# 2.1 Bootstrap Node.js LTS via fnm (avoids bleeding-edge system node breaking native addons)
if section_on shell; then
  if need_cmd fnm "Node.js LTS via fnm"; then
    echo "Setting up Node.js LTS (22) via fnm..."
    eval "$(fnm env --shell bash)"
    advance_progress "Node 22 (fnm install)"
    if fnm install 22; then
      run_step "Node 22 (fnm default)" fnm default 22
      run_step "Node 22 (fnm use)" fnm use 22
    else
      fail_step "Node 22 (fnm install) failed — re-run: fnm install 22"
    fi
  fi
elif command -v fnm >/dev/null 2>&1; then
  eval "$(fnm env --shell bash)"
fi
