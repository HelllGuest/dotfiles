# shellcheck shell=bash
# firewalld-kernel-guard.sh — refuse an nftables reload after a kernel upgrade.

# firewalld_kernel_guard [sysfs-nftables-path]
# Return 0 when nf_tables is already loaded, built in, or a loadable file
# exists. Return 1 (with a reboot hint) when the module is genuinely gone.
firewalld_kernel_guard() {
  local sysfs="${1:-/sys/module/nf_tables}" mod
  [[ -d $sysfs ]] && return 0
  mod="$(modinfo -n nf_tables 2>/dev/null || true)"
  if [[ -z $mod || ( $mod != *builtin* && ! -e $mod ) ]]; then
    echo "firewalld-lab-zones: running kernel $(uname -r) is missing nf_tables; reboot, then re-run" >&2
    return 1
  fi
}
