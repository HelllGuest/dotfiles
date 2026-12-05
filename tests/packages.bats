#!/usr/bin/env bats
# Package lists and install_pkgs: no AUR entry that lives in the official repos;
# opt-in services that nothing enables are reported by check.sh.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

# list FILE: package names in packages/FILE (comments and blanks dropped).
list() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$ROOT/packages/$1"; }

# require_pacman REASON PKG…: every PKG is in pacman.txt.
require_pacman() {
  local reason=$1 p missing=()
  shift
  for p; do list pacman.txt | grep -qx "$p" || missing+=("$p"); done
  ((${#missing[@]} == 0)) || {
    echo "pacman.txt is missing ($reason): ${missing[*]}"
    return 1
  }
}

@test "packages moved to extra are repo installs, not AUR builds" {
  require_pacman "official extra" curlie gnome-shell-extension-vitals
  run grep -xE 'curlie|gnome-shell-extension-vitals' <(list aur.txt)
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "GNOME runtime optional deps are installed" {
  # Without them core Settings/Shell/Files/portal features break.
  require_pacman "GNOME runtime dep" malcontent gst-plugin-pipewire pipewire-alsa \
    gvfs-mtp system-config-printer gst-thumbnailers papers
}

@test "GUI and runtime companion deps are installed" {
  # firewalld GUI, libvirt TPM, earlyoom alerts, yazi archives, AppArmor aa-notify, vivid LS_COLORS.
  require_pacman "companion optional dep" firewall-config swtpm systembus-notify 7zip python-notify2 tk vivid
}

@test "shell lint, format and test tools are installed" {
  # make lint / make fmt / make test and the global pre-commit hook need them.
  require_pacman "shell tooling" shellcheck shfmt bats
}

@test "flatpak.txt includes Flatseal" {
  list flatpak.txt | grep -qx com.github.tchx84.Flatseal
}

@test "no package is in both pacman.txt and aur.txt" {
  run comm -12 <(list pacman.txt | sort -u) <(list aur.txt | sort -u)
  echo "$output"
  [[ -z $output ]]
}

# aur_check AUR_TXT_LINES…: run check.sh's AUR list section against a stub
# pacman that knows curlie as an official package.
aur_check() {
  local T=$BATS_TEST_TMPDIR block
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
  block="$(extract_range "$ROOT/scripts/check.d/85-aur-bootvine.sh" \
    '^echo "--- AUR list ---"$' '^echo "--- Boot screen')" || {
      echo "AUR list section not found in scripts/check.d/85-aur-bootvine.sh"
      return 1
    }
  mkdir -p "$T/bin" "$T/packages"
  printf '#!/bin/sh\n[ "$1" = -Si ] && [ "$2" = curlie ]\n' >"$T/bin/pacman"
  chmod +x "$T/bin/pacman"
  printf '%s\n' "$@" >"$T/packages/aur.txt"
  PATH="$T/bin:$PATH" REPO_ROOT="$T" bash -c "$block"
}

@test "check.sh flags an aur.txt entry that reached the official repos" {
  run aur_check '# comment' 'curlie  # moved to extra' 'forgit' ''
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $'\n'$output$'\n' == *$'\n○ curlie (aur.txt) is in the official repos — move it to packages/pacman.txt\n'* ]]
  [[ $output != *forgit* ]]
  [[ $output != *'✓ no aur.txt entry'* ]]
}

@test "check.sh prints an all-clear when every aur.txt entry is AUR-only" {
  run aur_check forgit
  echo "$output"
  [[ $status -eq 0 ]]
  [[ $'\n'$output$'\n' == *$'\n✓ no aur.txt entry is in the official repos\n'* ]]
  [[ $'\n'$output != *$'\n○'* ]]
}

@test "check.sh reports tailscaled not enabled, with the setup order" {
  # Nothing enables tailscaled (opt-in network service): daemon, tailscale up,
  # then the firewall binding.
  grep -qF 'tailscaled not enabled — sudo systemctl enable --now tailscaled && sudo tailscale up, then bash security/scripts/firewalld-tailscale.sh' \
    "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh
}

# install_pkgs (pkg-lists.sh) under stub pacman/sudo: -Syu is atomic and refuses
# a badpkg target; -S installs one package; -Q checks the installed list.
install_pkgs_env() {
  local T=$BATS_TEST_TMPDIR
  mkdir -p "$T/ip/bin"
  cat >"$T/ip/bin/pacman" <<'STUB'
#!/usr/bin/env bash
set -e
case $1 in
  -Q)
    grep -qx -- "$2" "$IP_INSTALLED"
    ;;
  -Syu | -S)
    op=$1
    shift
    while [[ $# -gt 0 && $1 != -- ]]; do shift; done
    shift
    printf '%s %s\n' "$op" "$*" >>"$IP_LOG"
    bad=0
    for p in "$@"; do [[ $p == badpkg ]] && bad=1; done
    if ((bad)); then exit 1; fi
    printf '%s\n' "$@" >>"$IP_INSTALLED"
    ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$T/ip/bin/pacman"
  printf '#!/usr/bin/env bash\nexec "$@"\n' >"$T/ip/bin/sudo"
  chmod +x "$T/ip/bin/sudo"
  : >"$T/ip/installed"
  : >"$T/ip/log"
}

install_pkgs_run() {
  local T=$BATS_TEST_TMPDIR
  PATH="$T/ip/bin:$PATH" IP_INSTALLED="$T/ip/installed" IP_LOG="$T/ip/log" \
    bash -c 'source "$1"; shift; install_pkgs "$@"' _ \
    "$ROOT/provision/lib/pkg-lists.sh" "$@"
}

@test "install_pkgs installs the batch" {
  install_pkgs_env
  run install_pkgs_run good1 good2
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx good1 "$BATS_TEST_TMPDIR/ip/installed"
  grep -qx good2 "$BATS_TEST_TMPDIR/ip/installed"
  grep -q '^-Syu good1 good2$' "$BATS_TEST_TMPDIR/ip/log"
}

@test "install_pkgs keeps retrying after a failed target" {
  install_pkgs_env
  # badpkg comes first: a retry loop that returns early would never try good1.
  run install_pkgs_run badpkg good1
  echo "$output"
  [[ $status -ne 0 ]]
  [[ $output == *'still missing: badpkg'* ]]
  grep -qx good1 "$BATS_TEST_TMPDIR/ip/installed"
  run grep -qx badpkg "$BATS_TEST_TMPDIR/ip/installed"
  [[ $status -ne 0 ]]
  grep -q '^-S badpkg$' "$BATS_TEST_TMPDIR/ip/log"
  grep -q '^-S good1$' "$BATS_TEST_TMPDIR/ip/log"
}
