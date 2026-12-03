#!/usr/bin/env bats
# Package lists: no AUR entry that lives in the official repos; opt-in services
# that nothing enables are reported by check.sh.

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
