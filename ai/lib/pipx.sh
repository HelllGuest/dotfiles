# shellcheck shell=bash
# pipx.sh — locate the pipx binary directory without assuming ~/.local/bin.

pipx_bin_dir() {
  local dir=""
  if command -v pipx >/dev/null 2>&1; then
    dir="$(pipx environment --value PIPX_BIN_DIR 2>/dev/null || true)"
  fi
  [[ -n $dir ]] || dir="${PIPX_BIN_DIR:-${HOME}/.local/bin}"
  local home_bin="${HOME}/.local/bin"
  if command -v realpath >/dev/null 2>&1 \
    && [[ "$(realpath -m "$dir")" == "$(realpath -m "$home_bin")" ]]; then
    dir="$home_bin"
  fi
  printf '%s\n' "$dir"
}

pipx_path_prepend() {
  local dir
  dir="$(pipx_bin_dir)"
  export PATH="${dir}:${PATH}"
}
