#!/usr/bin/env bats
# Slice 2b: detonation capture + lab MCP scaffolding.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  DET="$ROOT/labs/scripts/lab-detonate.sh"
  MCP="$ROOT/labs/scripts/lab-mcp.sh"
  LS="$ROOT/labs/scripts/labs-setup.sh"
  ZONE_LIB="$ROOT/security/lib/lab-malware-zone.sh"
  ENTRY="$ROOT/labs/lab-capture/entrypoint.sh"
  FUNCS="$ROOT/stow/zsh/.shell-functions"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
}

# has FILE PATTERN…: FILE matches every (BRE) PATTERN; names the first missing one.
has() {
  local f=$1 p
  shift
  for p; do
    grep -q -- "$p" "$f" || {
      echo "missing in ${f#"$ROOT"/}: $p"
      return 1
    }
  done
}
# refute GREP_ARGS…: grep finds nothing (prints any match on failure).
refute() {
  run grep "$@"
  echo "$output"
  [[ $status -eq 1 ]]
}
# fn FILE NAME: the body of top-level function NAME (fail-closed slice).
fn() { extract_range "$1" "^$2\\(\\) \\{" '^}$'; }
# The `sudo podman run … lab-inetsim` command in capture-up.
inetsim_run() { extract_range "$DET" 'sudo podman run -d --name lab-inetsim' 'localhost/lab-capture:latest$'; }

@test "detonation and MCP files exist; scripts parse and are executable" {
  local f
  for f in labs/scripts/lab-detonate.sh labs/scripts/lab-mcp.sh labs/lab-capture/Containerfile \
    labs/lab-capture/inetsim.conf labs/lab-capture/entrypoint.sh labs/lab-web/mcp-playwright.sh \
    labs/lab-web/mcp-devtools.sh labs/lab-android/mcp-flutter.sh labs/lab-android/mcp-adb.sh \
    labs/mcp-host.example.json security/lib/lab-malware-zone.sh; do
    [[ -f $ROOT/$f ]] || {
      echo "missing $f"
      return 1
    }
  done
  for f in "$DET" "$MCP"; do
    [[ -x $f ]]
    bash -n "$f"
  done
}

@test "INetSim binds the malware gateway IP" {
  has "$ROOT/labs/lab-capture/inetsim.conf" 192.168.200.1
}

@test "lab-malware zone: DROP target, no masquerade or forward-ports, unbinds legacy zones" {
  has "$DET" ensure_lab_malware_zone
  has "$ROOT/security/scripts/firewalld-lab-zones.sh" ensure_lab_malware_zone
  has "$ZONE_LIB" set-target=DROP remove-masquerade remove-forward-port 'for z in block libvirt' \
    'still in libvirt' 'still in libvirt (runtime)' _lab_fw 'firewalld inactive' 'postcondition failed' \
    'failed to add port'
  refute -qE 'add-masquerade|add-forward-port' "$ZONE_LIB"
}

@test "lab-malware zone allows INetSim FTP and SMTP" {
  has "$ZONE_LIB" 21/tcp 25/tcp
}

@test "lab-detonate: virbr-malware, PolarProxy, linux/windows VM helpers" {
  has "$DET" virbr-malware PolarProxy linux-define windows-define
}

@test "MCP launchers: playwright, flutter, adb" {
  has "$ROOT/labs/lab-web/Containerfile" @playwright/mcp
  has "$MCP" mcp-playwright mcp-flutter
  has "$ROOT/labs/lab-android/Containerfile" android-tools
}

@test "shell functions and configure.sh expose the lab commands" {
  has "$FUNCS" 'lab-detonate()' 'lab-mcp()'
  has "$ROOT/provision/scripts/configure.sh" SETUP_DETONATE
}

@test "labs-setup delegates the lab-capture build to lab-detonate.sh setup" {
  # No double build.
  refute -q 'podman build.*lab-capture' "$LS"
  has "$LS" 'lab-detonate.sh" setup'
}

@test "labs-setup stops when lab-capture is missing after setup" {
  # The build lives in a step labs-setup tolerates failing: the image must be
  # checked after it.
  local setup_ln check_ln guard
  setup_ln="$(grep -n -m1 'lab-detonate.sh" setup' "$LS" | cut -d: -f1)"
  check_ln="$(grep -n -m1 'sudo podman image exists localhost/lab-capture:latest' "$LS" | cut -d: -f1)"
  [[ -n $setup_ln && -n $check_ln ]]
  ((check_ln > setup_ln))
  # Ends on the first line ending in `}`: one-line or shfmt's multi-line guard.
  guard="$(extract_range "$LS" '^sudo podman image exists localhost/lab-capture:latest' '}$')"
  echo "$guard"
  grep -q '|| {' <<<"$guard"
  grep -q 'exit 1' <<<"$guard"
}

@test "lab-detonate uses the rootful podman store" {
  grep -qE 'sudo podman build --network=host -t localhost/lab-capture:latest' "$DET"
  has "$DET" 'sudo podman image exists localhost/lab-capture:latest'
}

@test "lab-detonate status and virsh calls never hang on polkit" {
  has "$DET" 'sudo -n firewall-cmd --permanent --zone=lab-malware --list-interfaces' 'qemu:///system' \
    'grep -qw libvirt' 'sudo -n virsh -c qemu:///system'
  # Probing the uri triggers polkit / faillock for non-libvirt users.
  refute -q 'virsh -c qemu:///system uri' "$DET"
}

@test "virbr-malware needs dnsmasq and fails closed if it will not start" {
  has "$DET" 'failed to start virbr-malware' dnsmasq
  has "$ROOT/security/scripts/firewalld-lab-zones.sh" dnsmasq
}

@test "lab-capture entrypoint honors LAB_CAPTURE_BIND" {
  has "$ENTRY" LAB_CAPTURE_BIND
}

@test "linux-define seeds cloud-init and fails closed on a poweroff timeout" {
  has "$DET" --cloud-init 'aborted without creating a broken'
}

@test "lab-android and lab-mcp share the flutter volume without a per-start :U re-chown" {
  has "$FUNCS" 'lab-android-flutter:/opt/flutter"'
  has "$MCP" 'lab-android-flutter:/opt/flutter"'
  refute -q 'lab-android-.*:U' "$FUNCS" "$MCP"
}

@test "mcp-devtools passes --executablePath and falls back to mcp-playwright" {
  has "$ROOT/labs/lab-web/mcp-devtools.sh" 'exec /usr/local/bin/mcp-playwright' --executablePath
}

@test "lab-mcp mounts no host secrets" {
  refute -E '(-v|--bind).*\.ssh|\.gnupg' "$MCP"
}

@test "inetsim.conf uses only option names INetSim knows" {
  # http_port/https_port/dns_port/create_html_index were ignored with warnings.
  refute -qE '^(http_port|https_port|dns_port|create_html_index)[[:space:]]' "$ROOT/labs/lab-capture/inetsim.conf"
}

# INetSim (rootful, host network, parses malware traffic): minimal caps,
# no-new-privileges, read-only root; recreated so old broad containers go away.
@test "INetSim runs with minimal caps, no-new-privileges and a read-only root" {
  local run_cmd f
  run_cmd="$(inetsim_run)"
  for f in '--cap-drop ALL' '--cap-add NET_BIND_SERVICE' '--cap-add SETUID' '--cap-add SETGID' \
    '--cap-add CHOWN' '--security-opt no-new-privileges' '--read-only'; do
    grep -qF -- "$f" <<<"$run_cmd" || {
      echo "INetSim container must use $f"
      return 1
    }
  done
  refute -qE -- '--privileged|--cap-add (ALL|SYS_ADMIN|NET_ADMIN|DAC_OVERRIDE)' <<<"$run_cmd"
  # Old containers keep old caps.
  has "$DET" 'sudo podman rm -f lab-inetsim'
}

@test "every dir INetSim writes is a host volume prepared without DAC_OVERRIDE" {
  # Logs, SMTP mbox, FTP uploads, HTTP POST bodies.
  local run_cmd d
  run_cmd="$(inetsim_run)"
  for d in /var/log/inetsim /var/lib/inetsim/smtp /var/lib/inetsim/ftp/upload /var/lib/inetsim/http/postdata; do
    grep -qE ":${d}:Z\"" <<<"$run_cmd" || {
      echo "INetSim must mount $d from the host"
      return 1
    }
    grep -qF "$d" "$ENTRY"
  done
  has "$ENTRY" 'chown root:inetsim "\$d"' 'chmod 0775 "\$d"'
}

# Stub curl (writes "fakezip" to -o) and podman for the setup/fetch slices.
setup_stubs() {
  mkdir -p "$T/bin" "$T/log"
  printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { printf fakezip > "$2"; shift; }; shift; done\n' >"$T/bin/curl"
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/podman"
  chmod +x "$T/bin/"*
}
polarproxy_setup() {
  local body
  body="$(fn "$DET" cmd_setup)"
  PATH="$T/bin:$PATH" bash -c 'say(){ :; }; die(){ echo "DIE $*"; exit 3; }; ensure_net(){ :; }; sudo(){ :; }
  DET_DIR=$1 CAPTURE_LOG=$1 LAB_ROOT=$1 REPO_ROOT=$1 USER=x; '"$body"'; cmd_setup' _ "$T/log" 2>&1
}

# PolarProxy runs on the host: never install an unverified download.
@test "PolarProxy is not fetched without POLARPROXY_SHA256" {
  setup_stubs
  run polarproxy_setup
  echo "$output"
  [[ ! -e $T/log/PolarProxy && $output == *'PolarProxy skipped'* ]]
}

@test "PolarProxy with a wrong SHA-256 is not installed" {
  setup_stubs
  POLARPROXY_SHA256="$(printf '%064d' 0)" run polarproxy_setup
  echo "$output"
  [[ ! -e $T/log/PolarProxy && $output == *'SHA-256 mismatch'* ]]
}

# fetch_linux_base with a single image (URL, SHA-512 $1) into $T/base.qcow2.
fetch_alpine() {
  local body
  body="$(fn "$DET" fetch_linux_base)"
  PATH="$T/bin:$PATH" bash -c 'say(){ :; }; die(){ echo "DIE $*"; exit 3; }; '"$body"'
  ALPINE_IMAGES=("https://x/a.qcow2 $2"); LINUX_BASE=$1; fetch_linux_base' _ "$T/base.qcow2" "$1" 2>&1
}
good_sha() { printf fakezip | sha512sum | awk '{print $1}'; }

@test "both Alpine base images carry a pinned SHA-512" {
  run grep -cE '^  "https://dl-cdn.alpinelinux.org/[^ ]+ [0-9a-f]{128}"$' \
    < <(extract_range "$DET" '^ALPINE_IMAGES=\($' '^\)$')
  [[ $output == 2 ]]
}

@test "a tampered Alpine download is rejected and discarded" {
  setup_stubs
  run fetch_alpine "$(printf '%0128d' 0)"
  echo "$output"
  [[ $status -ne 0 ]]
  [[ ! -e $T/base.qcow2 && ! -e $T/base.qcow2.partial ]]
}

@test "a matching Alpine download is installed" {
  setup_stubs
  fetch_alpine "$(good_sha)"
  [[ -f $T/base.qcow2 ]]
}

@test "an existing Alpine image is re-checked against the pin, not trusted" {
  setup_stubs
  fetch_alpine "$(good_sha)" >/dev/null
  chmod u+w "$T/base.qcow2"
  printf 'old-unverified' >"$T/base.qcow2"
  run fetch_alpine "$(good_sha)"
  echo "$output"
  [[ $status -ne 0 && $output == *'matches no pinned'* ]]
  # One matching the pin is reused.
  chmod u+w "$T/base.qcow2"
  printf fakezip >"$T/base.qcow2"
  fetch_alpine "$(good_sha)" >/dev/null
}

# capture-up with a fake PolarProxy in $T/cl, stub nohup (logs a start) and
# pgrep (nothing running).
setup_capture() {
  setup_stubs
  mkdir -p "$T/cl/polarproxy"
  printf '#!/bin/sh\n' >"$T/cl/PolarProxy"
  printf '#!/bin/sh\necho started >>"%s/nohup.log"\n' "$T" >"$T/bin/nohup"
  printf '#!/bin/sh\nexit 1\n' >"$T/bin/pgrep"
  chmod +x "$T/cl/PolarProxy" "$T/bin/nohup" "$T/bin/pgrep"
}
capture_up() {
  local body
  body="$(fn "$DET" cmd_capture_up)"
  PATH="$T/bin:$PATH" bash -c 'say(){ :; }; die(){ echo "DIE $*"; exit 3; }; ensure_net(){ :; }; need(){ :; }; sudo(){ :; }
  CAPTURE_LOG=$1 BIND_IP=192.168.200.1; '"$body"'; cmd_capture_up; wait' _ "$T/cl" 2>&1
}
verify_polarproxy() { sha256sum "$T/cl/PolarProxy" | awk '{print $1}' >"$T/cl/PolarProxy.verified"; }
# PolarProxy is started in the background (nohup … &): give the stub a moment.
started() {
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [[ -e $T/nohup.log ]] && return 0
    sleep 0.2
  done
  return 1
}

@test "capture-up does not start a PolarProxy without a verified hash" {
  setup_capture
  run capture_up
  echo "$output"
  [[ $output == *'not installed by a verified setup'* ]]
  run started
  [[ $status -ne 0 ]]
}

@test "capture-up starts a verified PolarProxy" {
  setup_capture
  verify_polarproxy
  capture_up >/dev/null
  started
}

@test "capture-up does not start a PolarProxy changed after verification" {
  setup_capture
  verify_polarproxy
  printf 'tampered\n' >>"$T/cl/PolarProxy"
  capture_up >/dev/null
  run started
  [[ $status -ne 0 ]]
}

# Stub firewall-cmd: virbr-malware is in libvirt only when FW_IN_LIBVIRT is set.
unbind_legacy() {
  mkdir -p "$T/bin"
  cat >"$T/bin/firewall-cmd" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${FW_LOG:?}"
case "$*" in
  *"--zone=libvirt --list-interfaces"*) [[ -n ${FW_IN_LIBVIRT:-} ]] && echo "virbr0 virbr-malware" || echo "virbr0" ;;
  *"--list-interfaces"*) echo "" ;;
esac
EOF
  printf '#!/bin/sh\nwhile [ "$1" = -n ]; do shift; done\nexec "$@"\n' >"$T/bin/sudo"
  chmod +x "$T/bin/firewall-cmd" "$T/bin/sudo"
  : >"$T/fw.log"
  PATH="$T/bin:$PATH" FW_LOG="$T/fw.log" bash -c 'source "$1"; _lab_fw_unbind_legacy' _ "$ZONE_LIB"
  cat "$T/fw.log"
}

@test "_lab_fw_unbind_legacy skips an unbound virbr-malware (no ZONE_CONFLICT)" {
  unbind_legacy
  refute -q -- '--remove-interface=virbr-malware' "$T/fw.log"
}

@test "_lab_fw_unbind_legacy removes virbr-malware from libvirt only" {
  FW_IN_LIBVIRT=1 unbind_legacy
  grep -qx -- '--permanent --zone=libvirt --remove-interface=virbr-malware' "$T/fw.log"
  grep -qx -- '--zone=libvirt --remove-interface=virbr-malware' "$T/fw.log"
  refute -q -- '--zone=block --remove-interface=virbr-malware' "$T/fw.log"
}
