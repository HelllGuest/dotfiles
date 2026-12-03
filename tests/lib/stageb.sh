#!/usr/bin/env bash
# stageb.sh — test helpers for the Stage B installer (install.sh + its step files).

# stageb_source ROOT: print install.sh with provision/lib/install-steps.sh and
# every provision/steps/*.sh inlined where install.sh sources them, in run
# order. Text assertions (greps, ordering) read this instead of install.sh, so
# they keep working regardless of which file a line lives in.
# Fails (status 1, nothing printed) if install.sh no longer has either marker.
stageb_source() {
  local root=$1 line out="" seen_lib=0 seen_steps=0 in_loop=0 step
  while IFS= read -r line || [[ -n $line ]]; do
    if ((in_loop)); then
      [[ $line == "unset _step _steps" ]] && in_loop=0
      continue
    fi
    case $line in
      "source provision/lib/install-steps.sh")
        out+="$(<"$root/provision/lib/install-steps.sh")"$'\n'
        seen_lib=1
        ;;
      'for _step in "${_steps[@]}"; do')
        for step in "$root"/provision/steps/[0-9][0-9]-*.sh; do
          out+="$(<"$step")"$'\n'
        done
        seen_steps=1
        in_loop=1
        ;;
      *) out+="$line"$'\n' ;;
    esac
  done <"$root/install.sh"
  ((seen_lib && seen_steps)) || return 1
  printf '%s' "$out"
}
