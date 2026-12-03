# shellcheck shell=bash
# require_isolated DIR: fail unless HOME and every set XDG_*_HOME lie under
# DIR. Run it before a destructive script (uninstall.sh): one XDG var left
# pointing at the real home lets the script delete real files (the old
# uninstall test wiped ~/.local/state/dotfiles/theme this way).
require_isolated() {
  local d=${1%/} v
  for v in HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME; do
    if [[ -n ${!v:-} && ${!v} != "$d"/* ]]; then
      echo "require_isolated: $v=${!v} is outside $d" >&2
      return 1
    fi
  done
}
