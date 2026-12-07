#!/usr/bin/env bats
# firewalld-kernel-guard.sh: refuse only when nf_tables is genuinely unavailable.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$T/bin"
  cat >"$T/bin/modinfo" <<'MI'
#!/bin/sh
printf '%s\n' "${MODINFO_OUT:-}"
exit "${MODINFO_RC:-0}"
MI
  chmod +x "$T/bin/modinfo"
}

guard() {
  env PATH="$T/bin:$PATH" MODINFO_OUT="${MODINFO_OUT:-}" MODINFO_RC="${MODINFO_RC:-0}" \
    bash -c 'source "$1"; shift; firewalld_kernel_guard "$@"' _ \
    "$ROOT/security/lib/firewalld-kernel-guard.sh" "$@"
}

@test "refuses when modinfo fails and nf_tables is not loaded" {
  export MODINFO_RC=1
  run guard "$T/no-sysfs"
  echo "$output"
  [ "$status" -ne 0 ]
  [[ $output == *"missing nf_tables"* ]]
}

@test "continues when the sysfs module directory exists" {
  mkdir -p "$T/sysfs"
  run guard "$T/sysfs"
  [ "$status" -eq 0 ]
}

@test "continues when modinfo reports a built-in module" {
  export MODINFO_OUT='(builtin)'
  run guard "$T/no-sysfs"
  [ "$status" -eq 0 ]
}

@test "continues when modinfo reports an existing module file" {
  : >"$T/nf_tables.ko"
  export MODINFO_OUT="$T/nf_tables.ko"
  run guard "$T/no-sysfs"
  [ "$status" -eq 0 ]
}
