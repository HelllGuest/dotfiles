#!/usr/bin/env bats
# ./uninstall.sh in an isolated fake HOME + SYSTEM_ROOT (stub systemctl).

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  UNINSTALL="$ROOT/uninstall.sh"
  T="$BATS_TEST_TMPDIR"
  H="$T/home"
  R="$T/sysroot"
  KIT="$H/dev/ai-rules"
  ZEN="$H/.var/app/app.zen_browser.zen/.zen"
  ZEN_POL="$H/.local/share/flatpak/extension/app.zen_browser.zen.systemconfig"
  # Isolate XDG and the session so paths resolve under $H, never the host.
  export XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" XDG_STATE_HOME="$H/.local/state"
  unset XDG_CACHE_HOME DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR
  export GIT_CONFIG_GLOBAL="$H/.gitconfig"
  # shellcheck source=lib/isolation.sh
  source "$ROOT/tests/lib/isolation.sh"
  mkdir -p "$T/bin" "$H" "$R" "$KIT/skills/verify" "$KIT/git-hooks"
  printf '# rules\n' >"$KIT/AGENTS.md"
  printf '#!/bin/sh\n' >"$KIT/bin_agentsync"
  # systemctl never reaches the host; it records whether the unit symlink still
  # exists when the timer is disabled (units must go before stow).
  cat >"$T/bin/systemctl" <<EOF
#!/bin/sh
echo "systemctl \$*" >>"$T/systemctl.log"
if [ "\$1" = "--user" ] && [ "\$2" = "disable" ] && [ "\$4" = "tmp-semgrep-cleanup.timer" ]; then
    [ -L "$H/.config/systemd/user/tmp-semgrep-cleanup.timer" ] && echo "unit-present-at-disable" >>"$T/systemctl.log"
fi
exit 0
EOF
  chmod +x "$T/bin/systemctl"
  export PATH="$T/bin:$PATH"
  populate
}

# Everything uninstall.sh may remove, next to user files it must keep.
populate() {
  mkdir -p "$H/.config/kitty" "$H/.config/ghostty" "$H/.config/systemd/user" "$H/.local/bin" \
    "$H/.claude/skills/vendor-real" "$H/.gemini" "$H/.cursor/rules" "$H/.config/opencode" \
    "$ZEN/prof1" "$ZEN/prof2" "$H/.var/app/io.gitlab.librewolf-community/.librewolf" \
    "$ZEN_POL/x86_64/stable/policies" "$ZEN_POL/custom/stable/policies" "$H/.local/state/dotfiles/theme"
  # Stowed links (file, folded dir, dangling theme links), a user file, a foreign symlink.
  ln -s "$ROOT/stow/zsh/.zshrc" "$H/.zshrc"
  ln -s "$ROOT/stow/kitty/.config/kitty/kitty.conf" "$H/.config/kitty/kitty.conf"
  ln -s "$ROOT/stow/nvim/.config/nvim" "$H/.config/nvim"
  ln -s "$ROOT/stow/tmp-cleanup/.config/systemd/user/tmp-semgrep-cleanup.timer" \
    "$H/.config/systemd/user/tmp-semgrep-cleanup.timer"
  printf 'keep-me\n' >"$H/.bashrc"
  printf 'foreign\n' >"$T/foreign-file"
  ln -s "$T/foreign-file" "$H/.inputrc"
  ln -s "$ROOT/stow/ghostty/.config/ghostty/themes/deleted-dangling.conf" "$H/.config/ghostty/theme.local.conf"
  ln -s "$ROOT/stow/kitty/.config/kitty/themes/deleted-dangling.conf" "$H/.config/kitty/theme.local.conf"
  printf 'secops\n' >"$H/.local/state/dotfiles/theme/starship"
  printf 'colors: secops\n' >"$H/.local/state/dotfiles/theme/contour.yml"
  # AI: kit symlinks, unmodified / edited rule copies, a real vendor skill, kit hooksPath.
  ln -s "$KIT/bin_agentsync" "$H/.local/bin/agentsync"
  printf '#!/bin/sh\n' >"$H/.local/bin/cursor-agent"
  ln -s "$H/.local/bin/cursor-agent" "$H/.local/bin/agent"
  ln -s "$KIT/AGENTS.md" "$H/.gemini/AGENTS.md"
  ln -s "$KIT/skills/verify" "$H/.claude/skills/verify"
  cp "$KIT/AGENTS.md" "$H/.config/opencode/AGENTS.md"
  printf '@AGENTS.md\n' >"$H/.claude/CLAUDE.md"
  printf '# custom cursor rules\n' >"$H/.cursor/rules/00-agents-pointer.mdc"
  printf 'vendor\n' >"$H/.claude/skills/vendor-real/SKILL.md"
  git config --global core.hooksPath "$KIT/git-hooks"
  # Browsers: repo-tagged vs hand-written prefs, unmodified vs edited Zen policies, /etc policies.
  printf '// Zen Browser — privacy defaults (deployed by browser-hardening.sh)\n' >"$ZEN/prof1/user.js"
  printf '// custom user prefs\n' >"$ZEN/prof2/user.js"
  printf '// Deployed by security/scripts/browser-hardening.sh\n' \
    >"$H/.var/app/io.gitlab.librewolf-community/.librewolf/librewolf.overrides.cfg"
  # LibreWolf XDG layout: repo overrides, pinned (fixture) Chameleon vs an auto-updated one.
  LWX="$H/.var/app/io.gitlab.librewolf-community/config/librewolf/librewolf"
  mkdir -p "$LWX/p1/extensions" "$LWX/p2/extensions"
  printf '// Deployed by security/scripts/browser-hardening.sh\n' >"$LWX/librewolf.overrides.cfg"
  printf 'pinned' >"$LWX/p1/extensions/{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}.xpi"
  printf 'updated' >"$LWX/p2/extensions/{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}.xpi"
  printf 'user_pref("extensions.autoDisableScopes", 14); // browser-hardening.sh: Chameleon sideload\n' >"$LWX/p1/user.js"
  printf 'user_pref("mine", 1);\nuser_pref("extensions.autoDisableScopes", 14); // browser-hardening.sh: Chameleon sideload\n' >"$LWX/p2/user.js"
  CHAMELEON_XPI_SHA256="$(printf 'pinned' | sha256sum | awk '{print $1}')"
  export CHAMELEON_XPI_SHA256
  cp "$ROOT/security/browsers/policies/zen-policies.json" "$ZEN_POL/x86_64/stable/policies/policies.json"
  printf '{"policies":{"custom":true}}\n' >"$ZEN_POL/custom/stable/policies/policies.json"
  mkdir -p "$R/etc/opt/chrome/policies/managed" "$R/etc/brave/policies/managed" "$R/etc/firefox/policies"
  printf '{}\n' >"$R/etc/opt/chrome/policies/managed/00-privacy.json"
  printf '{}\n' >"$R/etc/brave/policies/managed/00-privacy.json"
  printf '{}\n' >"$R/etc/firefox/policies/policies.json"
  # Location.
  ln -s "$ROOT/security/scripts/vpn-location-sync.sh" "$H/.local/bin/vpn-location-sync"
  mkdir -p "$R/usr/local/bin" "$R/usr/local/share/vpn-location-sync" "$R/etc/geoclue/conf.d" \
    "$R/etc/NetworkManager/dispatcher.d" "$R/etc/polkit-1/rules.d"
  printf '#!/bin/sh\n' >"$R/usr/local/bin/vpn-location-sync"
  printf '0\n' >"$R/usr/local/share/vpn-location-sync/home.geolocation"
  printf '51.48\n0.0\n' >"$R/etc/geolocation"
  printf 'home-local\n' >"$R/etc/geolocation.local"
  printf '[static]\n' >"$R/etc/geoclue/conf.d/99-static-location.conf"
  printf '#!/bin/sh\n' >"$R/etc/NetworkManager/dispatcher.d/99-vpn-location"
  printf 'polkit\n' >"$R/etc/polkit-1/rules.d/50-vpn-location-sync.rules"
  # System files, a zram backup, GDM custom.conf without a backup.
  mkdir -p "$R/etc/sysctl.d" "$R/etc/systemd" "$R/etc/gdm" "$R/etc/dconf/db/gdm.d"
  printf 'vm.swappiness=10\n' >"$R/etc/sysctl.d/99-perf.conf"
  printf 'new-zram\n' >"$R/etc/systemd/zram-generator.conf"
  printf 'old-zram\n' >"$R/etc/systemd/zram-generator.conf.bak.20260101"
  printf '[daemon]\n' >"$R/etc/gdm/custom.conf"
  printf 'greeter\n' >"$R/etc/dconf/db/gdm.d/00-login-screen"
}

# uninstall ARGS…: run on the fake HOME / root. NO_STOW=1 skips the stow -D pass.
uninstall() {
  HOME="$H" require_isolated "$T" || return 1
  env HOME="$H" SYSTEM_ROOT="$R" AI_RULES_TARGET="$KIT" ${NO_STOW:+UNINSTALL_NO_STOW=1} \
    "$UNINSTALL" "$@" </dev/null 2>&1
}

@test "uninstall.sh is executable and parses; --help and --list work" {
  [[ -x $UNINSTALL ]]
  bash -n "$UNINSTALL"
  "$UNINSTALL" --help | grep -q -- --dry-run
  "$UNINSTALL" --list | grep -q '^stow '
}

@test "bad arguments exit 2" {
  local args
  for args in --bogus '--only stow --skip ai' '--only nonexistent'; do
    # shellcheck disable=SC2086 # split on purpose
    run "$UNINSTALL" $args
    [[ $status -eq 2 ]] || {
      echo "$args: status $status"
      return 1
    }
  done
}

@test "the isolation guard refuses an XDG dir outside the test dir" {
  # Outside $T but harmless: a missing guard could not delete anything real.
  XDG_STATE_HOME=/nonexistent/state run uninstall --yes
  echo "$output"
  [[ $status -ne 0 && $output == *'XDG_STATE_HOME='*'is outside'* ]]
  # Nothing was removed.
  [[ -L $H/.zshrc ]]
}

@test "a non-interactive run without --yes fails closed, even with a piped y" {
  HOME="$H" require_isolated "$T"
  run bash -c 'printf "y\n" | env HOME="$1" SYSTEM_ROOT="$2" AI_RULES_TARGET="$3" UNINSTALL_NO_STOW=1 "$4" 2>&1' \
    _ "$H" "$R" "$KIT" "$UNINSTALL"
  echo "$output"
  [[ $status -eq 1 && $output == *'requires --yes'* ]]
  [[ -L $H/.zshrc ]]
}

@test "--all --dry-run removes nothing and disables nothing" {
  NO_STOW=1 uninstall --all --dry-run >/dev/null
  [[ -L $H/.zshrc && -f $R/etc/sysctl.d/99-perf.conf ]]
  run grep -q disable "$T/systemctl.log"
  [[ $status -ne 0 ]]
}

@test "--yes removes stowed, folded and dangling theme links and theme state, nothing else" {
  NO_STOW=1 uninstall --yes >/dev/null
  local l
  for l in .zshrc .config/kitty/kitty.conf .config/nvim .config/ghostty/theme.local.conf \
    .config/kitty/theme.local.conf .config/systemd/user/tmp-semgrep-cleanup.timer; do
    [[ ! -L $H/$l ]] || {
      echo "still linked: $l"
      return 1
    }
  done
  [[ ! -e $H/.local/state/dotfiles/theme ]]
  # Never a real file or a foreign symlink.
  [[ -f $H/.bashrc && -L $H/.inputrc ]]
}

@test "--yes removes AI kit links and stock copies, keeps edited and vendor files" {
  NO_STOW=1 uninstall --yes >/dev/null
  [[ ! -L $H/.local/bin/agentsync && ! -L $H/.gemini/AGENTS.md && ! -L $H/.claude/skills/verify ]]
  [[ ! -e $H/.config/opencode/AGENTS.md && ! -e $H/.claude/CLAUDE.md ]]
  [[ -f $H/.cursor/rules/00-agents-pointer.mdc && -f $H/.claude/skills/vendor-real/SKILL.md ]]
  [[ -z $(git config --global --get core.hooksPath || true) ]]
}

@test "--yes leaves system, browser and location files alone" {
  NO_STOW=1 uninstall --yes >/dev/null
  [[ -f $R/etc/sysctl.d/99-perf.conf && -f $R/etc/opt/chrome/policies/managed/00-privacy.json ]]
  [[ -f $R/etc/geolocation && -f $R/etc/geolocation.local ]]
}

@test "user timers are disabled before stow removes their unit links" {
  NO_STOW=1 uninstall --yes >/dev/null
  grep -qF 'systemctl --user disable --now tmp-semgrep-cleanup.timer' "$T/systemctl.log"
  grep -qF unit-present-at-disable "$T/systemctl.log"
}

@test "the wallpaper rotation timer is disabled and its generated units removed" {
  local u="$H/.config/systemd/user"
  printf '# Written by desktop/scripts/wallpaper.sh\n' >"$u/wallpaper-rotate.timer"
  printf '# Written by desktop/scripts/wallpaper.sh\n' >"$u/wallpaper-rotate.service"
  NO_STOW=1 uninstall --yes >/dev/null
  [[ ! -e $u/wallpaper-rotate.timer && ! -e $u/wallpaper-rotate.service ]]
  grep -qF 'systemctl --user disable --now wallpaper-rotate.timer' "$T/systemctl.log"
}

@test "a hand-written wallpaper-rotate unit is kept" {
  local u="$H/.config/systemd/user"
  printf '[Timer]\n' >"$u/wallpaper-rotate.timer"
  NO_STOW=1 uninstall --yes >/dev/null
  [[ -f $u/wallpaper-rotate.timer ]]
}

@test "--skip ai keeps the AI symlinks" {
  NO_STOW=1 uninstall --skip units,ai --yes >/dev/null
  [[ -L $H/.gemini/AGENTS.md ]]
}

@test "--yes removes the agent link only when it points at cursor-agent" {
  NO_STOW=1 uninstall --yes >/dev/null
  [[ ! -L $H/.local/bin/agent ]]
  # A user's own link must survive (the second run sees a non-cursor-agent target).
  ln -s "$H/.bashrc" "$H/.local/bin/agent"
  NO_STOW=1 uninstall --yes >/dev/null
  [[ -L $H/.local/bin/agent ]]
}

@test "the real stow -D path removes stowed links and keeps user files" {
  command -v stow >/dev/null || skip "stow not installed"
  stow -d "$ROOT/stow" -t "$H" -R starship
  [[ -L $H/.config/starship.toml ]]
  uninstall --only stow --yes >/dev/null
  [[ ! -L $H/.config/starship.toml && -f $H/.bashrc ]]
}

@test "the system section disables services before deleting their unit files" {
  local dis rm
  dis="$(grep -n 'systemctl disable "\$_svc"' "$UNINSTALL" | cut -d: -f1)"
  rm="$(grep -n 'rm_root_path "\$dest"' "$UNINSTALL" | cut -d: -f1)"
  [[ -n $dis && -n $rm ]] && ((dis < rm))
  # Restricted /etc dirs (0750 polkit-1/rules.d) need a root existence check.
  grep -q root_path_exists "$UNINSTALL"
}

@test "the AI section keeps a custom hooksPath, merged OpenCode rules and a custom CLAUDE.md" {
  git config --global core.hooksPath /custom/hooks
  printf '# rules\n\n<!-- caveman-begin -->\nx\n<!-- caveman-end -->\n' >"$H/.config/opencode/AGENTS.md"
  printf '@AGENTS.md\n# local notes\n' >"$H/.claude/CLAUDE.md"
  uninstall --only ai --yes >/dev/null
  [[ $(git config --global --get core.hooksPath) == /custom/hooks ]]
  [[ -f $H/.config/opencode/AGENTS.md && -f $H/.claude/CLAUDE.md ]]
}

@test "the browsers section removes repo policies and prefs, keeps edited ones" {
  uninstall --only browsers --yes >/dev/null
  [[ ! -e $R/etc/opt/chrome/policies/managed/00-privacy.json ]]
  [[ ! -e $R/etc/brave/policies/managed/00-privacy.json && ! -e $R/etc/firefox/policies/policies.json ]]
  [[ ! -e $ZEN/prof1/user.js && -f $ZEN/prof2/user.js ]]
  [[ ! -e $ZEN_POL/x86_64/stable/policies/policies.json && -f $ZEN_POL/custom/stable/policies/policies.json ]]
  [[ ! -e $H/.var/app/io.gitlab.librewolf-community/.librewolf/librewolf.overrides.cfg ]]
  [[ ! -e $LWX/librewolf.overrides.cfg ]]
  [[ ! -e "$LWX/p1/extensions/{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}.xpi" ]]
  [[ -f "$LWX/p2/extensions/{3579f63b-d8ee-424f-bbb6-6d0ce3285e6a}.xpi" ]]
  [[ ! -e $LWX/p1/user.js && "$(cat "$LWX/p2/user.js")" == 'user_pref("mine", 1);' ]]
}

@test "the location section removes vpn-location-sync and /etc/geolocation*" {
  uninstall --only location --yes >/dev/null
  [[ ! -L $H/.local/bin/vpn-location-sync && ! -e $R/usr/local/bin/vpn-location-sync ]]
  [[ ! -e $R/etc/geolocation && ! -e $R/etc/geolocation.local ]]
}

@test "the system section removes the wallpaper login screen and its own extension; a foreign one stays" {
  local ext="$R/usr/local/share/gnome-shell/extensions/gdm-extension@pratap.fastmail.fm"
  local bg="$R/usr/local/share/backgrounds/dotfiles"
  mkdir -p "$R/etc/dconf/db/gdm.d/locks" "$ext" "$bg"
  printf 'k\n' >"$R/etc/dconf/db/gdm.d/40-gse-gdm"
  printf 'k\n' >"$R/etc/dconf/db/gdm.d/50-wallpaper"
  printf 'k\n' >"$R/etc/dconf/db/gdm.d/locks/50-wallpaper"
  printf 'img' >"$bg/login-0123456789ab.png"
  uninstall --only system --yes >/dev/null
  [[ ! -e $R/etc/dconf/db/gdm.d/40-gse-gdm && ! -e $R/etc/dconf/db/gdm.d/50-wallpaper ]]
  [[ ! -e $R/etc/dconf/db/gdm.d/locks/50-wallpaper && ! -e $bg ]]
  [[ -d $ext ]]
  : >"$ext/.installed-by-dotfiles"
  uninstall --only system --yes >/dev/null
  [[ ! -e $ext ]]
}

@test "the system section removes managed files, restores zram, keeps custom.conf without backup" {
  uninstall --only system --yes >/dev/null
  [[ ! -e $R/etc/sysctl.d/99-perf.conf && ! -e $R/etc/dconf/db/gdm.d/00-login-screen ]]
  [[ $(cat "$R/etc/systemd/zram-generator.conf") == old-zram ]]
  [[ -f $R/etc/gdm/custom.conf ]]
}
