#!/usr/bin/env bats
# firewalld-lab-zones.sh: refuse a kernel whose nf_tables module vanished.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$T/bin"
  cat >"$T/bin/modinfo" <<'MI'
#!/bin/sh
exit 1
MI
  chmod +x "$T/bin/modinfo"
}

@test "fails clearly when modinfo cannot find nf_tables and it is not loaded" {
  run env PATH="$T/bin:$PATH" NF_TABLES_SYSFS="$T/no-sysfs" \
    bash "$ROOT/security/scripts/firewalld-lab-zones.sh"
  echo "$output"
  [ "$status" -ne 0 ]
  [[ $output == *"missing nf_tables"* ]]
}
