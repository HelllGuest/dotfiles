# 06-disk.sh — part of HelllGuest/dotfiles (stage-a)
# shellcheck shell=bash
# Wizard step 4/11: target disk.
# Sourced by install.sh at top level, in order: shares its globals, set -e
# and ERR/EXIT traps exactly as if the code were inline.

# ── 1. choose disk ──────────────────────────────────────────
ui_step 4 Disk
if ((NONINTERACTIVE)); then
  [[ -n ${DISK:-} && -b ${DISK:-} && $(disk_type "$DISK") == disk ]] \
    || die "NONINTERACTIVE needs DISK=<whole-disk block device> in answers"
  ok "using DISK from answers: $DISK"
else
  while :; do
    mapfile -t DISKS < <(lsblk -dno PATH,TYPE 2>/dev/null | awk '$2 == "disk" { print $1 }')
    menu_args=()
    for d in "${DISKS[@]}"; do
      [[ -b $d ]] || continue
      IFS=$'\x1f' read -r _sz _model < <(lsblk_rows "$d" SIZE MODEL) || true
      menu_args+=("$d" "$(printf '%-7s %s' "${_sz:-?}" "${_model:-}")")
    done
    unset -v _sz _model
    menu_args+=("manual" "type a device path")

    _rc=0
    DISK="$(ui_menu "Select the target disk. AUTO wipes it entirely." "${menu_args[@]}")" || _rc=$?
    if ((_rc == ${T14S_RC_BACK:-10})); then
      unset -v _rc
      WIZARD_BACK=1
      return 0
    elif ((_rc != 0)); then
      die "no disk selected"
    fi
    unset -v _rc
    if [[ $DISK == manual ]]; then
      _rc=0
      DISK="$(WIZARD_CAN_BACK=1 ui_input "Target disk (e.g. /dev/nvme0n1)" "")" || _rc=$?
      if ((_rc == ${T14S_RC_BACK:-10})); then
        unset -v _rc
        continue
      fi
      if ((_rc != 0)); then die "no disk selected"; fi
      unset -v _rc
    fi
    [[ -b $DISK ]] || {
      ui_error "Not a block device: ${DISK:-<empty>}"
      continue
    }
    [[ $(disk_type "$DISK") == disk ]] || {
      ui_error "$DISK is not a whole disk."
      continue
    }
    break
  done
fi
DISK="$(readlink -f -- "$DISK" 2>/dev/null || printf '%s' "$DISK")"

# SMART health hint before any wipe (skip in Quick VM or when smartctl absent).
if ((! ${QUICK_VM:-0})) && command -v smartctl >/dev/null 2>&1; then
  _smart="$(smartctl -H "$DISK" 2>/dev/null | grep -i 'result' | head -1 || true)"
  if [[ -n $_smart ]]; then
    ui_info "SMART health for $DISK:
$_smart

Full report later: smartctl -a $DISK"
  fi
  unset -v _smart
elif ((! ${QUICK_VM:-0})); then
  warn "smartctl not on ISO — pacstrap will not include it unless you add smartmontools"
fi
