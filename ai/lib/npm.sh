# shellcheck shell=bash
# npm.sh — shared npm helpers for the AI installers.

# ensure_user_npm_prefix: print the npm global prefix, switching /usr or
# /usr/local to a user-owned ~/.npm-global so installs need no root.
ensure_user_npm_prefix() {
  local prefix
  prefix="$(npm config get prefix 2>/dev/null || true)"
  if [[ -z "$prefix" || "$prefix" == "/usr" || "$prefix" == "/usr/local" ]]; then
    prefix="${HOME}/.npm-global"
    mkdir -p "$prefix"
    npm config set prefix "$prefix" --location=user
    printf '>> npm prefix → %s\n' "$prefix" >&2
  fi
  printf '%s\n' "$prefix"
}
