#!/usr/bin/env bats
# kali-disposable + RE skill/extra installers parse and stay wired.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  K="$ROOT/labs/scripts/kali-disposable.sh"
  PREP="$ROOT/labs/scripts/kali-lan-host-prep.sh"
  ALIASES="$ROOT/stow/zsh/.shell-aliases"
  T="$BATS_TEST_TMPDIR"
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
# fn FILE NAME: the body of top-level function NAME (fail-closed slice).
fn() { extract_range "$1" "^$2\\(\\) \\{" '^}$'; }
in_check() { grep -q -- "$1" "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh; }
stageb() {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  stageb_source "$ROOT"
}

@test "installers exist, are executable and parse; package lists exist" {
  local f
  for f in "$K" "$ROOT/ai/scripts/install-re-skills.sh" "$ROOT/provision/scripts/install-re-extras.sh"; do
    [[ -x $f ]]
    bash -n "$f"
  done
  [[ -f $ROOT/packages/agent-skills-re.txt && -f $ROOT/packages/re-extra.txt ]]
}

@test "RE skill packs and firmware host packages are listed" {
  has "$ROOT/packages/agent-skills-re.txt" aicodeking/leanrea OrbitCurve/firmware-reverse-engineering \
    zhaoxuya520/reverse-skill:firmware-pentest
  has "$ROOT/packages/re-extra.txt" squashfs-tools
}

@test "kali defaults to an isolated net; NAT goes through firewalld's libvirt zone" {
  has "$K" 'KALI_NET:-isolated' cloud-init firewall-cmd zone=libvirt 'ip link set virbr0 up' virbr0-up.service
  # virbr0-up starts libvirt's default network first.
  has "$ROOT/system/etc/systemd/system/virbr0-up.service" 'net-start default'
}

@test "host packages, P15 nouveau block and Tailscale firewall are wired" {
  has "$ROOT/packages/pacman.txt" evolution-data-server wireless-regdb '^tailscale$'
  has "$ROOT/profiles/thinkpad-p15.sh" rd.driver.blacklist=nouveau 'install nouveau /bin/false'
  [[ -x $ROOT/security/scripts/firewalld-tailscale.sh ]]
  has "$ROOT/security/scripts/firewalld-tailscale.sh" tailscale0
  stageb | grep -q firewalld-tailscale.sh
  has "$ROOT/docs/fresh-install-coding-re.md" 'Brovi H155-381'
}

@test "kali resolves the guest IPv4 from current leases" {
  # --source lease, not source=lease (virsh syntax); never stale leases.
  has "$K" guest_ipv4 'domifaddr "\$VM_NAME" --source lease'
}

@test "ensure_nat_forward also runs for nat+lan" {
  fn "$K" ensure_nat_forward | grep -q 'nat+lan'
}

@test "net_args cleans up its XML and keeps virsh output off stdout" {
  local body
  body="$(fn "$K" net_args)"
  grep -q "trap 'rm -f -- \"\$xml\"' EXIT" <<<"$body"
  # $(net_args) must stay clean.
  grep -q 'net-define "\$xml" >&2' <<<"$body"
  grep -q 'net-start kali-isolated >&2' <<<"$body"
}

@test "cloud-init user-data has no top-level network: key and forces SSH password auth" {
  local ud
  ud="$(extract_range "$K" '^    cat >"\$ci_user" <<EOF$' '^EOF$')"
  run grep -q '^network:$' <<<"$ud"
  [[ $status -eq 1 ]]
  has "$K" 'PasswordAuthentication yes'
}

@test "save_kali_password writes 0600 without changing the caller's umask" {
  local body um
  body="$(fn "$K" kali_pass_path)"$'\n'"$(fn "$K" save_kali_password)"
  um="$(bash -c 'umask 022; ensure_vm_dir(){ :; }; NET_MODE=nat; KALI_PASS=TestPass123456789012
    KALI_PASS_FILE="$1/pw"; '"$body"'; save_kali_password; umask' _ "$T")"
  [[ $um == 0022 ]]
  [[ $(stat -c %a "$T/pw") == 600 ]]
}

@test "networked guests get a generated password persisted under VM_DIR" {
  # No fixed kali/kali on nat/lan.
  has "$K" resolve_kali_password kali-session.password
}

@test "the Kali image is pinned to a release dir and SHA-256" {
  has "$K" kali-linux-2026.3-cloud-genericcloud-amd64.tar.xz \
    087a9c43b6082b0a6aae666debe26c9edf6e3960a90952fc94720e755d628e58 KALI_IMAGE_SHA256
  # current/ drops the file on the next release.
  run grep -q cloud-images/current/ "$K"
  [[ $status -eq 1 ]]
  local url ver
  url="$(grep -oE 'https://kali\.download/cloud-images/kali-[0-9.]+/kali-linux-[^"]+\.tar\.xz' "$K" | head -1)"
  [[ -n $url ]]
  ver="${url#*/cloud-images/kali-}"
  ver="${ver%%/*}"
  [[ $url == *"/kali-linux-${ver}-cloud-"* ]]
}

@test "the default Kali image URL is live" {
  # On in CI (CI=true) unless KALI_TEST_NET says otherwise: the offline
  # format-stable sandbox sets KALI_TEST_NET=0.
  local net=${KALI_TEST_NET:-}
  [[ -n $net || ${CI:-} != true ]] || net=1
  [[ $net == 1 ]] || skip "set KALI_TEST_NET=1 to probe the live URL"
  local url code
  url="$(grep -oE 'https://kali\.download/cloud-images/kali-[0-9.]+/kali-linux-[^"]+\.tar\.xz' "$K" | head -1)"
  code="$(curl -fsSIL -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || echo 000)"
  echo "HTTP $code: $url"
  [[ $code == 200 ]]
}

@test "RE skills: selective filter documented, shared lib, probed by check.sh, run by install.sh" {
  has "$ROOT/ai/scripts/install-re-skills.sh" owner/repo:skill1,skill2 lib/agent-skills.sh
  in_check firmware-pentest
  in_check memory-forensics
  in_check firmware-security-reports
  stageb | grep -q install-re-skills.sh
}

@test "kali shell aliases: isolated by default, NAT and LAN variants" {
  has "$ALIASES" kali-up-nat kali-up-lan attach-lan 'start --isolated' 'kali-lan-check\|lan-check'
  has "$ROOT/desktop/gnome/keybindings.md" 'kali-up-lan\|kali-up-nat\|kali-lan'
}

@test "LAN mode: macvtap bridge, DHCP-only eth1 that cannot take DNS or the default route" {
  has "$K" "mode='bridge'" KALI_LAN_IFACE 20-lan-eth1.network 'UseDNS=no' 99-kali-public-dns.conf \
    05-kali-eth1.network 'accept-ra: false' 'UseGateway=no' 'use-routes: false' lan-check attach-lan \
    ensure_guest_lan_dhcp restore_lan_nm resolve_lan_iface 'managed yes'
  # The RJ45 addresses are flushed so Wi-Fi keeps the default route.
  has "$PREP" 'ip addr flush' 'valid_lan_iface "\$IFACE" /sys/class/net'
  [[ -f $ROOT/system/etc/polkit-1/rules.d/50-kali-lan-host-prep.rules ]]
}

# kali-lan-host-prep runs as root without a password (polkit): only a physical
# wired Ethernet NIC may be flushed, never Wi-Fi, the VPN tunnel or virtual links.
@test "valid_lan_iface accepts only a physical wired NIC" {
  local body bad sys="$T/sys"
  body="$(fn "$PREP" valid_lan_iface)"
  mk() {
    mkdir -p "$sys/$1"
    echo "$2" >"$sys/$1/type"
    [[ $3 != dev ]] || mkdir -p "$sys/$1/device"
    [[ -z ${4:-} ]] || mkdir -p "$sys/$1/$4"
  }
  mk enp1s0 1 dev
  mk wlan0 1 dev wireless
  mk wlp2s0 1 dev phy80211
  mk proton0 65534 none
  mk virbr0 1 none
  mk veth0 1 none
  bash -c "$body"$'\n''valid_lan_iface "$1" "$2"' _ enp1s0 "$sys" >/dev/null
  for bad in wlan0 wlp2s0 proton0 virbr0 veth0 missing0 .. ../enp1s0 'en p' aaaaaaaaaaaaaaaa; do
    run bash -c "$body"$'\n''valid_lan_iface "$1" "$2"' _ "$bad" "$sys"
    [[ $status -ne 0 ]] || {
      echo "accepted: $bad"
      return 1
    }
  done
}

@test "help documents LAN mode and KALI_LAN_IFACE" {
  run bash "$K" help
  [[ $output == *KALI_LAN_IFACE* ]]
  [[ $output == *nat+lan* || $output == *attach-lan* || $output == *--lan* ]]
  run bash "$K"
  [[ ${output,,} == *isolated* || $output == *kali-disposable* ]]
}

@test "an empty --lan-iface fails closed with a clear error" {
  # /sys/class/net/ itself must not count as an interface.
  run bash "$K" attach-lan --lan-iface ""
  echo "$output"
  [[ $status -ne 0 ]]
  grep -qiE 'non-empty|empty|LAN iface' <<<"$output"
}

@test "RE extras enable freshclam and charge thresholds" {
  has "$ROOT/provision/scripts/install-re-extras.sh" clamav-freshclam thinkpad-charge-thresholds.sh
  has "$ROOT/system/scripts/thinkpad-charge-thresholds.sh" charge_control_start_threshold
}

@test "browsers.sh honors SUDO_ASKPASS; VSCodium has no Cursor-only keys" {
  has "$ROOT/security/lib/browsers.sh" SUDO_ASKPASS
  run grep -q cursor.general "$ROOT/stow/vscode/.config/VSCodium/User/settings.json"
  [[ $status -eq 1 ]]
}
