#!/usr/bin/env bats
# P15 Gen 1 Optimus profile + Stage A handoff (20SU).

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  PROFILE="$ROOT/profiles/thinkpad-p15.sh"
  INST="$ROOT/scripts/arch-install-p15.sh"
}

# mock_dmi DIR [FILE VALUE]…: a fake /sys/class/dmi/id (other fields empty).
mock_dmi() {
  local dir=$1 f
  shift
  mkdir -p "$dir"
  for f in product_family product_version product_name product_sku chassis_type; do : >"$dir/$f"; done
  while (($# >= 2)); do
    printf '%s\n' "$2" >"$dir/$1"
    shift 2
  done
}
mock_p15() {
  mock_dmi "$T/p15" product_family "ThinkPad P15 Gen 1" product_version "ThinkPad P15 Gen 1" \
    product_name 20SUS2FJ00 product_sku LENOVO_MT_20SU chassis_type 10
}
mock_t14s() {
  mock_dmi "$T/cr" product_family "ThinkPad T14s Gen 3" product_name 21CRS1PU00 \
    product_sku "LENOVO_MT_21CR_BU_Think_FM_ThinkPad T14s Gen 3" chassis_type 10
}

@test "P15 scripts and templates exist and parse" {
  local f
  for f in scripts/arch-install-p15.sh profiles/thinkpad-p15.sh provision/lib/dmi.sh \
    system/templates/thinkpad-charge-thresholds.conf provision/lib/stage-a-handoff.sh \
    provision/scripts/detect-profile.sh; do
    [[ -f $ROOT/$f ]] || {
      echo "missing: $f"
      return 1
    }
    [[ $f != *.sh ]] || bash -n "$ROOT/$f"
  done
  [[ -x $INST && -x $PROFILE ]]
}

@test "arch-install-p15.sh is a thin handoff to the in-repo Stage A" {
  grep -q 'stage_a_handoff p15' "$INST"
  grep -q 'stage-a/install.sh' "$INST"
  run grep -E 'cryptsetup|pacstrap' "$INST"
  echo "embedded Stage A body: $output"
  [[ $status -eq 1 ]]
}

@test "GDM udev keeps NVIDIA (0x10de) after Stage B gdm-setup" {
  grep -q 0x10de "$ROOT/system/gdm/etc/udev/rules.d/61-gdm-wayland.rules"
}

@test "the P15 profile sets up NVIDIA, charge thresholds and checks sbctl keys" {
  grep -q nvidia "$PROFILE"
  grep -q thinkpad-charge-thresholds.sh "$PROFILE"
  grep -q 61-thinkpad-charge-limit.rules "$PROFILE"
  grep -q /var/lib/sbctl/keys "$PROFILE"
}

@test "laptop.sh delegates to the T14s profile and returns to apply-profile.sh" {
  grep -q '\$REPO_ROOT/profiles/thinkpad-t14s.sh' "$ROOT/profiles/laptop.sh"
  grep -q 'return 0' "$ROOT/profiles/laptop.sh"
  # Sourced from outside the repo root on T14s DMI: delegates, caller survives.
  mkdir -p "$T/repo/profiles" "$T/repo/provision/lib"
  cp "$ROOT/provision/lib/dmi.sh" "$T/repo/provision/lib/"
  cp "$ROOT/profiles/laptop.sh" "$T/repo/profiles/"
  printf 'echo DELEGATED_T14S\n' >"$T/repo/profiles/thinkpad-t14s.sh"
  mock_dmi "$T/dmi" product_family "ThinkPad T14s Gen 3" product_name 21CRS1PU00 product_sku LENOVO_MT_21CR
  run env DMI_SYSFS_ROOT="$T/dmi" bash -c 'cd /tmp && source "$1" && echo CALLER_SURVIVED' _ "$T/repo/profiles/laptop.sh"
  echo "$output"
  [[ $output == *DELEGATED_T14S* && $output == *CALLER_SURVIVED* ]]
}

@test "is_thinkpad_p15 matches 20SU" {
  grep -qE '(^|[[:space:]_/])20SU' "$ROOT/provision/lib/dmi.sh"
  mock_p15
  # shellcheck source=../provision/lib/dmi.sh
  source "$ROOT/provision/lib/dmi.sh"
  DMI_SYSFS_ROOT="$T/p15" is_thinkpad_p15
}

@test "detect-profile returns thinkpad-p15 on a P15 Gen 1" {
  mock_p15
  [[ $(DMI_SYSFS_ROOT="$T/p15" bash "$ROOT/provision/scripts/detect-profile.sh") == thinkpad-p15 ]]
}

@test "a T14s (21CR) is not detected as a P15" {
  mock_t14s
  run env DMI_SYSFS_ROOT="$T/cr" bash -c 'source "$1"; is_thinkpad_p15' _ "$ROOT/provision/lib/dmi.sh"
  [[ $status -ne 0 ]]
  [[ $(DMI_SYSFS_ROOT="$T/cr" bash "$ROOT/provision/scripts/detect-profile.sh") != thinkpad-p15 ]]
}

@test "the in-repo Stage A seeds the Optimus kernel options" {
  local canon="$ROOT/stage-a" chroot
  [[ -f $canon/lib/80-chroot-setup.sh ]] || skip "no Stage A checkout"
  # Chroot code = entry script + its stages (lib/chroot/, when split).
  chroot=("$canon/lib/80-chroot-setup.sh")
  [[ -d $canon/lib/chroot ]] && chroot+=("$canon"/lib/chroot/*.sh)
  grep -q 'nvidia_drm.modeset=1' "${chroot[@]}"
  grep -q 'intel_iommu=on' "${chroot[@]}"
}
