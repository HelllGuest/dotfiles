#!/usr/bin/env bats
# install.sh and its installers must not skip silently: failures are recorded,
# AUR/flatpak installers retry per package and exit non-zero on anything
# missing, and check.sh flags missing packages, empty dock slots and shortcuts.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  CHK="$ROOT/scripts/check.d/80-install-completeness.sh"
  # Prefix for bash -c snippets: the real step helpers, sourced as install.sh does.
  helpers="source $(printf %q "$ROOT/provision/lib/install-steps.sh")"
  # Minimal PATH: real yay/paru/flatpak/sudo must never be reachable.
  mkdir -p "$T/bin" "$T/core"
  core bash sh sed grep cat tr dirname env mktemp rm
  SP="$T/bin:$T/core"
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  # shellcheck source=../stage-a/tests/lib/extract.sh
  source "$ROOT/stage-a/tests/lib/extract.sh"
}

# core CMD…: link the real CMDs into the minimal PATH dir $T/core.
core() {
  local c
  for c; do [[ -e $T/core/$c ]] || ln -s "$(command -v "$c")" "$T/core/$c"; done
}
list() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$ROOT/packages/$1"; }
# The check.sh "Install completeness" section (fail-closed slice).
check_block() { extract_range "$CHK" '^echo "--- Install completeness ---"$' '^unset _fp '; }

@test "install.sh has no quiet skipped fallbacks" {
  local code
  code="$(sed -e 's/#.*//' <(stageb_source "$ROOT"))"
  # Step failures go through run_step / fail_step.
  run grep -nE '\|\|[[:space:]]*(echo|true)' <<<"$code"
  echo "$output"
  [[ $status -eq 1 ]]
  # Missing pacman.txt prerequisites go through need_cmd.
  run grep -nE 'echo "Skipping [^"]*\((npm|npx|node|podman|pacman)' <<<"$code"
  echo "$output"
  [[ $status -eq 1 ]]
}

@test "install.sh installs pacman.txt with install_pkgs and keeps sudo alive" {
  # install_pkgs owns -Syu + per-package retry; the step must call it.
  grep -q 'install_pkgs "\${pkgs\[@\]}"' <(stageb_source "$ROOT")
  grep -q 'pacman -Syu --needed --noconfirm -- "\${pkgs\[@\]}"' "$ROOT/provision/lib/pkg-lists.sh"
  grep -q 'sudo -n -v' <(stageb_source "$ROOT")
}

@test "AI preset runs aur before ai" {
  grep -q 'aur ai check' "$ROOT/install.sh"
  grep -q 'AI & RE stack (aur, ai, check' "$ROOT/install.sh"
}

@test "git-setup installs the pinentry package, not pinentry-gnome3" {
  # pinentry-gnome3 is a file in the pinentry package; asking pacman for it
  # aborts the whole batch.
  grep -q 'install_pkgs git git-delta pinentry' "$ROOT/desktop/scripts/git-setup.sh"
  grep -q 'for _c in git delta pinentry-gnome3' "$ROOT/desktop/scripts/git-setup.sh"
  run grep -q 'install_pkgs .*pinentry-gnome3' "$ROOT/desktop/scripts/git-setup.sh"
  [[ $status -eq 1 ]]
}

@test "run_step and need_cmd record failures and continue" {
  local out
  out="$(bash -c "$helpers"'
run_step "Demo" false
run_step "Ok" true
need_cmd definitely-not-a-command-xyz "Demo tool" || true
printf "%s|" "$INSTALL_FAILED" "${INSTALL_FAIL_REASONS[@]}"' 2>/dev/null | tail -1)"
  echo "$out"
  [[ $out == "1|Demo failed — re-run: false|Demo tool not installed: 'definitely-not-a-command-xyz' missing (packages/pacman.txt install failed?)|" ]]
}

# A repo copy with the AUR/flatpak installers, stub pacman (installed set in
# $T/installed), stub sudo, and a yay whose batch install always fails while a
# single install succeeds unless the name is "broken".
setup_installers() {
  mkdir -p "$T/repo/provision/scripts" "$T/repo/provision/lib" "$T/repo/packages"
  cp "$ROOT/provision/scripts/install-aur.sh" "$ROOT/provision/scripts/install-flatpaks.sh" "$T/repo/provision/scripts/"
  cp "$ROOT/provision/lib/pkg-lists.sh" "$ROOT/provision/lib/no-ai.sh" "$T/repo/provision/lib/"
  cat >"$T/bin/pacman" <<EOF
#!/bin/sh
[ "\$1" = -Q ] && grep -qx "\$2" "$T/installed"
EOF
  cat >"$T/bin/yay" <<EOF
#!/bin/sh
echo "\$*" >>"$T/yay.log"
shift 4
[ "\$#" -eq 1 ] || exit 1
[ "\$1" = broken ] && exit 1
echo "\$1" >>"$T/installed"
EOF
  printf '#!/bin/sh\n"$@"\n' >"$T/bin/sudo"
  chmod +x "$T/bin/"*
  : >"$T/installed"
}
install_aur() { PATH="$SP" bash "$T/repo/provision/scripts/install-aur.sh" 2>&1; }

@test "install-aur.sh retries per package with --sudoloop" {
  setup_installers
  printf '%s\n' '# comment' 'forgit  # inline' 'blesh-git' >"$T/repo/packages/aur.txt"
  run install_aur
  echo "$output"
  [[ $status -eq 0 ]]
  grep -q -- '--sudoloop' "$T/yay.log"
  # Every entry installed, inline comment stripped.
  grep -qx forgit "$T/installed"
  grep -qx blesh-git "$T/installed"
}

@test "install-aur.sh exits 1 and names a package that stays missing" {
  setup_installers
  printf '%s\n' forgit broken >"$T/repo/packages/aur.txt"
  run install_aur
  echo "$output"
  [[ $status -ne 0 && $output == *'✗ AUR packages not installed: broken'* ]]
}

@test "install-aur.sh exits 1 without an AUR helper" {
  setup_installers
  printf '%s\n' forgit >"$T/repo/packages/aur.txt"
  rm "$T/bin/yay"
  run install_aur
  echo "$output"
  [[ $status -ne 0 ]]
}

@test "install-flatpaks.sh retries per app, names the missing one, skips --user apps" {
  setup_installers
  printf '%s\n' '# c' 'org.a.App' 'org.b.Broken' 'org.c.User' >"$T/repo/packages/flatpak.txt"
  echo org.c.User >"$T/fpuser" # already installed --user by the user
  cat >"$T/bin/flatpak" <<EOF
#!/bin/sh
case "\$1" in
  remote-add) exit 0 ;;
  install) last=""; for a; do last="\$a"; done
           [ "\$#" -eq 6 ] || exit 1
           [ "\$last" = org.b.Broken ] && exit 1
           echo "\$last" >>"$T/fp" ;;
  list) case " \$* " in
          *" --user "*) cat "$T/fpuser" ;;
          *" --system "*) cat "$T/fp" 2>/dev/null ;;
          *) cat "$T/fp" "$T/fpuser" 2>/dev/null ;;
        esac ;;
esac
EOF
  chmod +x "$T/bin/flatpak"
  run env PATH="$SP" bash "$T/repo/provision/scripts/install-flatpaks.sh"
  echo "$output"
  [[ $status -ne 0 ]]
  grep -qx org.a.App "$T/fp"
  grep -q '✗ flatpaks not installed: org.b.Broken$' <<<"$output"
  # No second --system copy of a --user app.
  run grep -qx org.c.User "$T/fp"
  [[ $status -eq 1 ]]
}

@test "install-flatpaks.sh gives Android Studio X11 for the emulator's xcb-only Qt" {
  setup_installers
  printf '%s\n' com.google.AndroidStudio >"$T/repo/packages/flatpak.txt"
  : >"$T/fpuser"
  cat >"$T/bin/flatpak" <<EOF
#!/bin/sh
case "\$1" in
  install) for a; do last="\$a"; done; echo "\$last" >>"$T/fp" ;;
  list) case " \$* " in *" --user "*) cat "$T/fpuser" ;; *) cat "$T/fp" 2>/dev/null ;; esac ;;
  override) echo "\$*" >>"$T/override.log" ;;
esac
EOF
  chmod +x "$T/bin/flatpak"
  run env PATH="$SP" bash "$T/repo/provision/scripts/install-flatpaks.sh"
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx 'override --user --socket=x11 --env=QT_QPA_PLATFORM=xcb com.google.AndroidStudio' "$T/override.log"
}

@test "dock and shortcut apps are in the package lists" {
  local p
  for p in extension-manager gnome-tweaks gnome-characters nautilus gnome-text-editor wl-clipboard; do
    list pacman.txt | grep -qx "$p" || {
      echo "pacman.txt must include $p"
      return 1
    }
  done
  # Sticky is a dock favorite.
  list flatpak.txt | grep -qx com.vixalien.sticky
}

@test "check.sh completeness section covers every list and uses check_fail" {
  local block want
  block="$(check_block)"
  for want in 'pacman.txt packages' 'aur.txt packages' 'flatpaks not installed' \
    'dock favorites with no installed app' 'runs nothing' 'GNOME extensions not installed'; do
    grep -q "$want" <<<"$block" || {
      echo "not covered: $want"
      return 1
    }
  done
}

# 22-login-shell.sh with stub getent/usermod/sudo/zsh and a fake /etc/shells.
setup_login_shell() {
  mkdir -p "$T/sh/bin" "$T/sh/etc"
  core cut readlink mkdir
  cat >"$T/sh/bin/getent" <<EOF
#!/bin/sh
echo "u:x:1000:1000::/home/u:\$LOGIN_SHELL"
EOF
  printf '#!/bin/sh\necho "$*" >>"%s/sh/usermod.log"\n' "$T" >"$T/sh/bin/usermod"
  printf '#!/bin/sh\n"$@"\n' >"$T/sh/bin/sudo"
  printf '#!/bin/sh\n' >"$T/sh/bin/zsh"
  printf '#!/bin/sh\n' >"$T/sh/bin/zoxide"
  chmod +x "$T/sh/bin/"*
}
login_shell() { # LOGIN_SHELL, /etc/shells content, [INSTALL_SECTIONS]
  local blk
  blk="$(<"$ROOT/provision/steps/22-login-shell.sh")"
  printf '%s\n' "$2" >"$T/sh/etc/shells"
  LOGIN_SHELL="$1" USER=u PATH="$T/sh/bin:$T/core" INSTALL_SECTIONS="${3:-}" bash -c "$helpers
${blk//\/etc\/shells/$T/sh/etc/shells}
echo FAILED=\$INSTALL_FAILED" 2>&1
}

@test "login shell: bash is switched to zsh" {
  setup_login_shell
  run login_shell /bin/bash "$T/sh/bin/zsh"
  echo "$output"
  grep -q -- "-s $T/sh/bin/zsh u" "$T/sh/usermod.log"
  [[ ${lines[-1]} == FAILED=0 ]]
}

@test "login shell: zsh is left alone" {
  setup_login_shell
  run login_shell "$T/sh/bin/zsh" "$T/sh/bin/zsh"
  echo "$output"
  [[ ! -e $T/sh/usermod.log && ${lines[-1]} == FAILED=0 ]]
}

@test "login shell: zsh missing from /etc/shells is a recorded failure" {
  setup_login_shell
  run login_shell /bin/bash /bin/bash
  echo "$output"
  [[ ${lines[-1]} == FAILED=1 ]]
}

@test "login shell: missing zoxide is a recorded failure, not a silent skip" {
  setup_login_shell
  rm -f "$T/sh/bin/zoxide"
  run login_shell /bin/bash "$T/sh/bin/zsh"
  echo "$output"
  [[ ${lines[-1]} == FAILED=1 ]]
  grep -q 'zoxide (shell config) not installed' <<<"$output"
}

@test "login shell: --zsh does not report zoxide twice (15-zsh owns it)" {
  setup_login_shell
  rm -f "$T/sh/bin/zoxide"
  run login_shell /bin/bash "$T/sh/bin/zsh" zsh
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 ]]
  [[ $output != *'zoxide (shell config)'* ]]
}

# 15-zsh.sh under stub sudo/stow (log their args), with a fake HOME. LEFT= lists
# step variables still set afterwards (none should be).
zsh_step() { # INSTALL_SECTIONS [no-zoxide]
  mkdir -p "$T/home"
  core mkdir uname
  mkdir -p "$T/modules/usr/lib/modules/$(uname -r)"
  printf '#!/bin/sh\necho "sudo $*" >>"%s/calls.log"\n' "$T" >"$T/bin/sudo"
  printf '#!/bin/sh\necho "stow $*" >>"%s/calls.log"\n' "$T" >"$T/bin/stow"
  chmod +x "$T/bin/sudo" "$T/bin/stow"
  # The stubbed pacman installs nothing, so stand in for an installed zoxide.
  [[ ${2:-} == no-zoxide ]] || printf '#!/bin/sh\n' >"$T/bin/zoxide"
  chmod +x "$T/bin/zoxide" 2>/dev/null || true
  (cd "$ROOT" && INSTALL_SECTIONS="$1" HOME="$T/home" PATH="$SP" \
    DOTFILES_MODULES_ROOT="$T/modules" bash -c "$helpers"'
progress_line() { :; }
source provision/steps/15-zsh.sh
echo "FAILED=$INSTALL_FAILED TICKS=$INSTALL_STEP/$(count_progress_steps provision/steps/15-zsh.sh) LEFT=${ZSH_PACKAGES+set}${ZSH_STOW_PACKAGES+set}"' 2>&1)
}

@test "zsh section: installs only the shell packages and stows only their configs" {
  run zsh_step zsh
  echo "$output"
  [[ ${lines[-1]} == 'FAILED=0 TICKS=2/2 LEFT=' ]]
  grep -qx 'sudo pacman -Syu --needed --noconfirm -- zsh git stow fzf eza bat zoxide starship atuin fastfetch btop vivid' "$T/calls.log"
  [[ $(grep -c '^stow ' "$T/calls.log") == 5 ]]
  local p
  for p in zsh starship atuin fastfetch btop; do
    grep -qx "stow -d stow -R -t $T/home $p" "$T/calls.log"
  done
}

@test "zsh section: a missing zoxide is a recorded failure, not a silent skip" {
  run zsh_step zsh no-zoxide
  echo "$output"
  [[ ${lines[-1]} == 'FAILED=1 TICKS=2/2 LEFT=' ]]
  grep -q 'zoxide (zsh cd hook) not installed' <<<"$output"
}

@test "zsh section: the package failure hint is a runnable installer command" {
  grep -q 're-run: ./install.sh --zsh' "$ROOT/provision/steps/15-zsh.sh"
  run grep -q 'run_step "zsh packages"' "$ROOT/provision/steps/15-zsh.sh"
  [[ $status -eq 1 ]]
}

@test "zsh section: real stow links the shell configs into an empty home" {
  core stow perl readlink mkdir uname
  mkdir -p "$T/home" "$T/modules/usr/lib/modules/$(uname -r)"
  printf '#!/bin/sh\n' >"$T/bin/sudo"
  printf '#!/bin/sh\n' >"$T/bin/zoxide"
  chmod +x "$T/bin/sudo" "$T/bin/zoxide"
  cd "$ROOT"
  INSTALL_SECTIONS=zsh HOME="$T/home" PATH="$SP" DOTFILES_MODULES_ROOT="$T/modules" run bash -c "$helpers"'
progress_line() { :; }
source provision/steps/15-zsh.sh
echo "FAILED=$INSTALL_FAILED"'
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 ]]
  local f
  for f in .zshrc .zsh-plugins .shell-functions .config/starship.toml .config/atuin/config.toml \
    .config/fastfetch/config.jsonc .config/btop/btop.conf; do
    [[ $(readlink -f "$T/home/$f") == "$ROOT/stow/"*/"$f" ]] || {
      echo "not linked into the repo: ~/$f"
      return 1
    }
  done
  [[ ! -e $T/home/.bashrc && ! -e $T/home/.config/kitty ]]
}

@test "zsh section is opt-in: a full run leaves it out" {
  run zsh_step ""
  echo "$output"
  [[ ${lines[-1]} == 'FAILED=0 TICKS=0/1 LEFT=' && ! -e $T/calls.log ]]
}

@test "zsh section: its packages are in pacman.txt (git: Stage A base) and its stow packages exist" {
  local pkgs stows p
  pkgs="$(sed -n 's/^  ZSH_PACKAGES=(\(.*\))$/\1/p' "$ROOT/provision/steps/15-zsh.sh")"
  stows="$(sed -n 's/^  ZSH_STOW_PACKAGES=(\(.*\))$/\1/p' "$ROOT/provision/steps/15-zsh.sh")"
  [[ -n $pkgs && -n $stows ]]
  grep -qE '^[[:space:]]*networkmanager sudo zsh git ' "$ROOT/stage-a/lib/50-packages.sh"
  for p in $pkgs; do [[ $p == git ]] || list pacman.txt | grep -qx "$p" || {
    echo "not in pacman.txt: $p"
    return 1
  }; done
  for p in $stows; do [[ -d $ROOT/stow/$p ]] || {
    echo "no stow package: $p"
    return 1
  }; done
}

@test "zsh section also runs the login shell and atuin steps; shell still does" {
  local f
  for f in 22-login-shell.sh 24-atuin.sh; do
    grep -qx 'if section_on shell || section_picked zsh; then' "$ROOT/provision/steps/$f"
  done
  [[ $(INSTALL_SECTIONS=zsh bash -c 'source "$1"; count_progress_steps "$2"/provision/steps/*.sh' _ \
    "$ROOT/provision/lib/install-steps.sh" "$ROOT") == 3 ]]
}

# 24-atuin.sh with a stub atuin that logs HISTFILE and its arguments.
atuin_step() {
  local blk
  blk="$(<"$ROOT/provision/steps/24-atuin.sh")"
  XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data" PATH="$T/sh/bin:$T/core" bash -c "$helpers
$blk
echo FAILED=\$INSTALL_FAILED" 2>&1
}
setup_atuin() {
  mkdir -p "$T/sh/bin"
  core mkdir
  printf '#!/bin/sh\necho "HISTFILE=$HISTFILE $*" >>"%s/sh/atuin.log"\n' "$T" >"$T/sh/bin/atuin"
  chmod +x "$T/sh/bin/atuin"
}

@test "atuin: a fresh install without history neither fails nor calls atuin" {
  setup_atuin
  run atuin_step
  echo "$output"
  [[ ${lines[-1]} == FAILED=0 && $output == *'no shell history yet'* ]]
  [[ ! -e $T/sh/atuin.log ]]
}

@test "atuin imports the XDG zsh history via HISTFILE, once" {
  setup_atuin
  mkdir -p "$T/state/zsh"
  echo ': 1:0;ls' >"$T/state/zsh/history"
  atuin_step >/dev/null
  cat "$T/sh/atuin.log"
  grep -qx "HISTFILE=$T/state/zsh/history import zsh" "$T/sh/atuin.log"
  # Re-running install.sh must not re-import (atuin duplicates entries).
  run atuin_step
  echo "$output"
  [[ $(grep -c 'import zsh' "$T/sh/atuin.log") -eq 1 && $output == *'already imported'* ]]
}

@test "install.sh detects a mid-run kernel upgrade; npm comes from fnm" {
  grep -q '/usr/lib/modules/$(uname -r)' <(stageb_source "$ROOT")
  # npm is not in pacman.txt: the need_cmd hint names the fnm source.
  grep -q 'need_cmd npm "OpenCode" "$NODE_SRC"' <(stageb_source "$ROOT")
}

@test "check.sh completeness reports and counts each problem" {
  local C="$T/chk" block want
  block="$(check_block)"
  mkdir -p "$C/bin" "$C/repo/packages" "$C/repo/desktop/gnome" "$C/repo/desktop/scripts" "$C/repo/provision/lib" \
    "$C/home/.local/share/applications" "$C/home/.local/share/gnome-shell/extensions/good@ext"
  cp "$ROOT/provision/lib/pkg-lists.sh" "$ROOT/provision/lib/no-ai.sh" "$ROOT/provision/lib/dmi.sh" "$C/repo/provision/lib/"
  cp "$ROOT/desktop/scripts/theme-setup.sh" "$C/repo/desktop/scripts/"
  mkdir -p "$C/repo/desktop/lib"
  cp "$ROOT/desktop/lib/app-dirs.sh" "$C/repo/desktop/lib/"
  printf '%s\n' present missing-pkg >"$C/repo/packages/pacman.txt"
  printf '%s\n' aur-present >"$C/repo/packages/aur.txt"
  printf '%s\n' org.ok.App org.gone.App >"$C/repo/packages/flatpak.txt"
  printf '%s\n' good@ext gone@ext >"$C/repo/desktop/gnome/extensions.txt"
  : >"$C/home/.local/share/applications/ok.desktop"
  printf '%s\n' present aur-present >"$C/installed"
  cat >"$C/bin/pacman" <<EOF
#!/bin/sh
[ "\$1" = -Q ] && grep -qx "\$2" "$C/installed"
EOF
  printf '#!/bin/sh\n[ "$1" = list ] && echo org.ok.App\n' >"$C/bin/flatpak"
  cat >"$C/bin/gsettings" <<'EOF'
#!/bin/sh
case "$*" in
  list-schemas) echo org.gnome.shell ;;
  "get org.gnome.shell favorite-apps") echo "['ok.desktop', 'gone.desktop']" ;;
  "get org.gnome.settings-daemon.plugins.media-keys custom-keybindings") echo "['/k0/', '/k1/', '/k2/']" ;;
  *custom-keybinding:/k0/\ command) echo "'present-cmd'" ;;
  *custom-keybinding:/k1/\ command) echo "'not-installed-cmd --flag'" ;;
  *custom-keybinding:/k2/\ command) echo "''" ;;
  *\ name) echo "'Shortcut'" ;;
esac
EOF
  printf '#!/bin/sh\n' >"$C/bin/present-cmd"
  printf '#!/bin/sh\n' >"$C/bin/wl-copy"
  chmod +x "$C/bin/"*
  core cut readlink mkdir
  run env HOME="$C/home" XDG_CONFIG_HOME="$C/home/.config" XDG_CACHE_HOME="$C/home/.cache" \
    XDG_DATA_HOME="$C/home/.local/share" DMI_SYSFS_ROOT="$C/none" PCI_SYSFS_ROOT="$C/none" \
    THEME_OLD_GDM_BIN="$C/none" THEME_OLD_GDM_HOOK="$C/none" REPO_ROOT="$C/repo" PATH="$C/bin:$T/core" \
    bash -c 'CHECK_FAILED=0; check_fail() { printf "✗ %s\n" "$*"; CHECK_FAILED=$((CHECK_FAILED+1)); }
'"$block"'
echo "FAILS=$CHECK_FAILED"'
  echo "$output"
  for want in '✗ pacman.txt packages not installed: missing-pkg' '✓ all aur.txt packages installed' \
    '✗ flatpaks not installed: org.gone.App' '✗ dock favorites with no installed app (empty icon): gone.desktop' \
    "✗ shortcut 'Shortcut': 'not-installed-cmd' not installed" "✗ shortcut 'Shortcut' runs nothing (empty command)" \
    '✗ GNOME extensions not installed: gone@ext'; do
    [[ $output == *"$want"* ]] || {
      echo "not reported: $want"
      return 1
    }
  done
  [[ ${lines[-1]} == FAILS=6 ]]
  # An installed shortcut command passes.
  [[ $output != *"present-cmd' not installed"* ]]
}

flatpak_targets() { REPO_ROOT="$ROOT" bash -c 'source "$1"; flatpak_targets' _ "$ROOT/provision/lib/pkg-lists.sh"; }

@test "flatpak_targets includes Android Studio by default" {
  flatpak_targets | grep -qx com.google.AndroidStudio
}

@test "MINIMAL_PACKAGES=1 skips Android Studio but keeps Flatseal" {
  local fp
  fp="$(MINIMAL_PACKAGES=1 flatpak_targets)"
  run grep -qx com.google.AndroidStudio <<<"$fp"
  [[ $status -eq 1 ]]
  grep -qx com.github.tchx84.Flatseal <<<"$fp"
}

@test "SKIP_MOBILE_DEV=1 skips Android Studio" {
  run grep -qx com.google.AndroidStudio < <(SKIP_MOBILE_DEV=1 flatpak_targets)
  [[ $status -eq 1 ]]
}

@test "ai-rules/install.sh: missing jq is a failure, not a skip" {
  local K="$T/kit"
  mkdir -p "$K/home/.config/Code/User" "$K/src"
  # Outside the git checkout: no agentsync on the repo.
  cp -R "$ROOT/ai/rules" "$K/src/ai-rules"
  core mkdir cp mv ln find chmod rmdir basename head tail sort cmp git realpath touch awk wc cut install diff ls date
  run env HOME="$K/home" XDG_CONFIG_HOME="$K/home/.config" XDG_DATA_HOME="$K/home/.local/share" \
    PATH="$T/core" bash "$K/src/ai-rules/install.sh" "$K/target"
  echo "$output" | tail -5
  [[ $status -eq 1 ]]
  # Names the unmerged settings file and summarises failures.
  [[ $output == *"✗ jq missing: telemetry opt-outs not merged into $K/home/.config/Code/User/settings.json"* ]]
  grep -q 'Finished with .* failure' <<<"$output"
}

@test "check.sh dry-runs stow for every package" {
  # Not a fixed symlink list (htoprc/.zshrc slipped past).
  grep -q 'stow -d "$REPO_ROOT/stow" -n -R -t "$HOME"' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh
}

@test "a step whose script is missing records a failure, not a quiet skip" {
  # An empty dir stands in for a checkout missing provision/scripts/install-fonts.sh.
  mkdir -p "$T/empty"
  run bash -c "cd $(printf %q "$T/empty") && $helpers"'
source "$1"
echo "FAILED=$INSTALL_FAILED"' _ "$ROOT/provision/steps/14-fonts.sh"
  echo "$output"
  [[ ${lines[-1]} == FAILED=1 && $output == *'Font install failed'* ]]
}

# A step sourced with no command run: run_step only ticks, bash/getent/need_cmd
# are stubs. Prints "<ticks> <count_progress_steps total>" for the step.
ticks() {
  local step="$1"
  shift
  (cd "$ROOT" && env "$@" XDG_CONFIG_HOME="$T/cfg" bash -c "$helpers"'
run_step() { advance_progress "$1"; }
need_cmd() { return 0; }
bash() { :; }
getent() { echo "u:x:1:1::/home/u:$(command -v zsh)"; }
progress_line() { :; }
source "$1"
echo "$INSTALL_STEP $(count_progress_steps "$1")"' _ "provision/steps/$step")
}

@test "opt-outs and already-done checks still tick the bar, so a clean run ends at N/N" {
  local c got
  for c in '30-gnome-session.sh SKIP_THEME=1 SKIP_RICE=1' \
    '36-apps.sh SKIP_FOXCAGE=1' \
    '40-hardening.sh SKIP_OPS_HYGIENE=1' \
    '35-ai.sh SKIP_OLLAMA=1 MINIMAL_PACKAGES=1' \
    '22-login-shell.sh'; do
    # shellcheck disable=SC2086 # word-split "step VAR=1 …" on purpose
    got="$(ticks $c)"
    got=${got##*$'\n'}
    echo "$c -> $got"
    [[ $got =~ ^([0-9]+)\ ([0-9]+)$ && ${BASH_REMATCH[1]} == "${BASH_REMATCH[2]}" ]]
  done
}

@test "stow step links every package with the minimal-stow fallback when GNU stow is absent" {
  local r="$T/repo"
  mkdir -p "$r/provision/lib" "$r/scripts" "$r/stow/a/.config/x" "$r/stow/b" "$T/home"
  cp "$ROOT/scripts/minimal-stow.sh" "$r/scripts/"
  # skel cleanup and system-setup are out of scope here.
  printf 'remove_unmodified_skel() { :; }\nremove_stage_a_seeds() { :; }\nremove_app_templates() { :; }\n' >"$r/provision/lib/skel.sh"
  echo 1 >"$r/stow/a/.config/x/f"
  echo 2 >"$r/stow/b/.rc"
  core chmod mkdir realpath find ln
  run env PATH="$SP" HOME="$T/home" bash -c "cd $(printf %q "$r") && $helpers"'
run_step() { advance_progress "$1"; }
bash() { :; }
source "$1"
echo "FAILED=$INSTALL_FAILED"' _ "$ROOT/provision/steps/20-stow.sh"
  echo "$output"
  [[ $output == *'minimal-stow fallback'* && ${lines[-1]} == FAILED=0 ]]
  [[ $(readlink "$T/home/.rc") == "$r/stow/b/.rc" ]]
  [[ $(readlink "$T/home/.config/x/f") == "$r/stow/a/.config/x/f" ]]
}
