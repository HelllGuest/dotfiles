#!/usr/bin/env bats
# Theme: stock Adwaita (desktop/scripts/theme-setup.sh), old Orchis/Tela/Bibata gone,
# Full-pack UUIDs in extensions.txt, repo dconf leaves gtk-theme / blur trees alone.

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  TS="$ROOT/desktop/scripts/theme-setup.sh"
  EXT="$ROOT/desktop/gnome/extensions.txt"
  U="$ROOT/desktop/gnome/dconf/user.conf"
  FULL_PACK=(blur-my-shell@aunetx custom-osd@neuromorph status-tray@keithvassallo.com
    tiling-assistant@leleat-on-github hotedge@jonathan.jdoda.ca kiwimenu@kemma
    copyous@boerdereinar.dev wiggly@mojarch restartto@tiagoporsch.github.io)
}

list() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$ROOT/packages/$1"; }
# refute GREP_ARGS…: grep finds nothing (prints any match on failure).
refute() {
  run grep "$@"
  echo "$output"
  [[ $status -eq 1 ]]
}

# A home with every Orchis-era leftover, stub gsettings/sudo, and the old GDM
# reverter ($T/old-gdm) that removes its pacman hook ($T/old-hook).
setup_ts() {
  H="$T/home"
  B="$T/bin"
  mkdir -p "$B" "$H/.config/gtk-4.0" "$H/.config/systemd/user/default.target.wants" \
    "$H/.local/share/themes/Orchis-Dark/gtk-4.0" "$H/.local/share/dotfiles"
  : >"$T/gsettings.log"
  cat >"$B/gsettings" <<EOF
#!/bin/bash
echo "gsettings \$*" >>"$T/gsettings.log"
case \$1 in
  get)
    case \$* in
      *gtk-theme*) echo "'\${GTK_THEME_GET-Adwaita}'" ;;
      *icon-theme*) echo "'\${ICON_THEME_GET-Adwaita}'" ;;
      *cursor-theme*) echo "'\${CURSOR_THEME_GET-Adwaita}'" ;;
      *user-theme*name*) echo "'\${USER_THEME_GET-}'" ;;
      *) echo "''" ;;
    esac
    ;;
  list-schemas) echo org.gnome.shell.extensions.user-theme ;;
esac
exit 0
EOF
  printf '#!/bin/sh\necho "sudo $*" >>"%s/sudo.log"\nexec "$@"\n' "$T" >"$B/sudo"
  # -Qkk: $PACMAN_QKK is the integrity report; every package query fails.
  printf '#!/bin/sh\n[ "$1" = -Qkk ] && printf "%%s\\n" "${PACMAN_QKK-}"\nexit 1\n' >"$B/pacman"
  printf '#!/bin/sh\nexit 0\n' >"$B/systemctl"
  printf '#!/bin/sh\necho "revert $*" >>"%s/old-gdm.log"\nrm -f "%s/old-hook" "$0"\n' "$T" "$T" >"$T/old-gdm"
  chmod +x "$B/"* "$T/old-gdm"
  : >"$T/old-hook"
  printf '[Unit]\n' >"$H/.config/systemd/user/theme-sync.service"
  ln -s ../theme-sync.service "$H/.config/systemd/user/default.target.wants/theme-sync.service"
  : >"$H/.local/share/dotfiles/theme-setup.sh"
  local f
  for f in gtk.css assets; do ln -s "$H/.local/share/themes/Orchis-Dark/gtk-4.0/$f" "$H/.config/gtk-4.0/$f"; done
  echo mine >"$H/.config/gtk-4.0/gtk-dark.css"
}
theme_setup() {
  HOME="$H" XDG_RUNTIME_DIR="$T/none" DBUS_SESSION_BUS_ADDRESS="${TS_BUS-unix:path=/fake}" \
    THEME_OLD_GDM_BIN="$T/old-gdm" THEME_OLD_GDM_HOOK="$T/old-hook" PATH="$B:$PATH" bash "$TS" "$@" 2>&1
}

@test "the old theme is gone from the package lists" {
  local p
  for p in orchis-theme tela-icon-theme bibata-cursor-theme-bin gnome-shell-extension-appindicator; do
    refute -qx "$p" <(list pacman.txt) <(list aur.txt)
  done
  # Theme-build-only dependencies.
  for p in sassc imagemagick python-pillow; do refute -qx "$p" <(list pacman.txt); done
}

@test "nothing references the old theme any more" {
  [[ ! -e $ROOT/scripts/gdm-shell-theme.sh ]]
  run bash -c 'git -C "$1" grep -lI -e Orchis -e Tela-blue -e Bibata-Modern -e gdm-shell-theme \
    -- desktop stow scripts install.sh packages | grep -v "^desktop/scripts/theme-setup.sh$"' _ "$ROOT"
  echo "$output"
  [[ -z $output ]]
  grep -q Adwaita "$TS"
}

@test "the Full extension pack is fetched and listed" {
  grep -q 'install_ego_zip "blur-my-shell@aunetx"' "$ROOT/desktop/scripts/fetch-gnome-extensions.sh"
  local u
  for u in "${FULL_PACK[@]}"; do grep -qx "$u" "$EXT"; done
}

@test "repo dconf and the GDM greeter set no theme keys and carry no look trees" {
  local k s
  for k in gtk-theme icon-theme cursor-theme cursor-size; do
    refute -q "^$k=" "$U" "$ROOT/system/gdm/etc/dconf/db/gdm.d/00-login-screen"
  done
  for s in user-theme blur-my-shell; do
    refute -q "^\[org/gnome/shell/extensions/$s" "$U" "$ROOT/desktop/gnome/dconf/extensions.conf"
  done
}

@test "user.conf enables the Full pack and user-theme, not the dropped extensions" {
  local en u
  en="$(grep '^enabled-extensions=' "$U")"
  for u in user-theme@gnome-shell-extensions.gcampax.github.com "${FULL_PACK[@]}"; do
    [[ $en == *"'$u'"* ]] || {
      echo "not enabled: $u"
      return 1
    }
  done
  for u in appindicatorsupport@rgcjonas.gmail.com gnome-clipboard@b00f.github.io; do
    [[ $en != *"'$u'"* ]]
    refute -qx "$u" "$EXT"
  done
}

@test "install.sh runs theme-setup.sh" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q 'run_step "Theme setup" bash desktop/scripts/theme-setup.sh' <(stageb_source "$ROOT")
}

@test "backup-gsettings drops theme keys and whole look trees only" {
  mkdir -p "$T/bbin"
  cat >"$T/bbin/dconf" <<'EOF'
#!/bin/sh
cat <<'D'
[org/gnome/desktop/interface]
gtk-theme='CustomTheme'
icon-theme='CustomIcons'
cursor-theme='Adwaita'
cursor-size=32
accent-color='blue'

[org/gnome/shell/extensions/blur-my-shell/panel]
blur=true

[org/gnome/shell/extensions/user-theme]
name='CustomTheme'

[org/gnome/shell/extensions/blur-my-shell-notes]
kept=true
D
EOF
  chmod +x "$T/bbin/dconf"
  PATH="$T/bbin:$PATH" GSETTINGS_OUT="$T/snap.conf" bash "$ROOT/desktop/scripts/backup-gsettings.sh" >/dev/null
  cat "$T/snap.conf"
  grep -q "^accent-color='blue'" "$T/snap.conf"
  refute -qE '^(gtk-theme|icon-theme|cursor-theme|cursor-size)=' "$T/snap.conf"
  refute -q '^\[org/gnome/shell/extensions/\(blur-my-shell/panel\|user-theme\)\]' "$T/snap.conf"
  # Names that merely start alike are kept.
  grep -q '^\[org/gnome/shell/extensions/blur-my-shell-notes\]' "$T/snap.conf"
}

@test "theme-setup --check flags the old GDM hook even before Adwaita is applied" {
  setup_ts
  run theme_setup --check
  echo "$output"
  [[ $status -eq 1 && $output == *'old Orchis GDM hook'* ]]
}

@test "theme-setup without a session bus fails and touches nothing" {
  setup_ts
  TS_BUS='' run theme_setup
  echo "$output"
  [[ $status -ne 0 && $output == *'no session D-Bus'* ]]
  [[ -e $T/old-hook && -d $H/.local/share/themes/Orchis-Dark ]]
  [[ ! -e $T/sudo.log && ! -s $T/gsettings.log ]]
}

@test "theme-setup removes the Orchis leftovers and resets to Adwaita" {
  setup_ts
  run theme_setup
  echo "$output"
  [[ $status -eq 0 ]]
  grep -qx "sudo $T/old-gdm revert" "$T/sudo.log"
  [[ ! -e $T/old-hook ]]
  [[ ! -e $H/.config/systemd/user/theme-sync.service ]]
  [[ ! -e $H/.local/share/dotfiles && ! -e $H/.local/share/themes/Orchis-Dark ]]
  [[ ! -L $H/.config/gtk-4.0/gtk.css ]]
  # A real user file is kept.
  [[ $(cat "$H/.config/gtk-4.0/gtk-dark.css") == mine ]]
  grep -q 'gsettings reset org.gnome.desktop.interface gtk-theme' "$T/gsettings.log"
  grep -q 'gsettings reset org.gnome.desktop.interface icon-theme' "$T/gsettings.log"
  grep -qE 'gsettings (reset|set) org.gnome.shell.extensions.user-theme name' "$T/gsettings.log"
  # user.conf owns color-scheme and accent-color.
  refute -q 'color-scheme\|accent-color' "$T/gsettings.log"
  theme_setup --check
}

@test "theme-setup is re-runnable without reverting again" {
  setup_ts
  theme_setup >/dev/null
  : >"$T/sudo.log"
  : >"$T/gsettings.log"
  theme_setup >/dev/null
  [[ ! -s $T/sudo.log ]]
  grep -q 'reset org.gnome.desktop.interface gtk-theme' "$T/gsettings.log"
}

@test "theme-setup --check reports what is not Adwaita (status 2)" {
  setup_ts
  theme_setup >/dev/null
  GTK_THEME_GET='' run theme_setup --check
  [[ $status -eq 2 && $output == *'could not read gtk-theme'* ]]
  GTK_THEME_GET=CustomTheme run theme_setup --check
  [[ $status -eq 2 && $output == *CustomTheme* ]]
  ICON_THEME_GET=CustomIcons run theme_setup --check
  [[ $status -eq 2 && $output == *icon-theme* ]]
  USER_THEME_GET=CustomTheme run theme_setup --check
  [[ $status -eq 2 && $output == *user-theme* ]]
}

@test "an orphaned old GDM hook is flagged, then removed as root" {
  setup_ts
  theme_setup >/dev/null
  : >"$T/old-hook"
  run theme_setup --check
  [[ $status -eq 1 && $output == *'old Orchis GDM hook'* ]]
  : >"$T/sudo.log"
  theme_setup >/dev/null
  grep -qx "sudo rm -f $T/old-hook" "$T/sudo.log"
  [[ ! -e $T/old-hook ]]
  theme_setup --check
}

# pack NAME [gdm]: a theme-packs.sh state file under the fake home.
pack() {
  local d="$H/.local/share/dotfiles/theme-packs/.installed"
  mkdir -p "$d"
  printf 'pack=%s\ncolor=dark\ngdm=%s\n' "$1" "${2:-0}" >"$d/$1"
}
PATCHED='warning: gnome-shell: /usr/share/gnome-shell/gnome-shell-theme.gresource (SHA256 checksum mismatch)'

@test "an installed theme pack keeps its theme keys (install.sh re-runs theme-setup)" {
  setup_ts
  pack fluent
  run theme_setup
  echo "$output"
  [[ $status -eq 0 && $output == *'theme pack installed (fluent)'* ]]
  refute -q 'gsettings reset' "$T/gsettings.log"
  # The Orchis cleanup still runs.
  [[ ! -e $T/old-hook ]]
}

@test "--force resets to Adwaita even with a pack installed" {
  setup_ts
  pack fluent
  run theme_setup --force
  echo "$output"
  [[ $status -eq 0 ]]
  grep -q 'gsettings reset org.gnome.desktop.interface gtk-theme' "$T/gsettings.log"
}

@test "a login-screen-only tool does not block the Adwaita reset" {
  setup_ts
  pack gse-gdm
  run theme_setup
  grep -q 'gsettings reset org.gnome.desktop.interface gtk-theme' "$T/gsettings.log"
}

@test "--check accepts an applied pack and flags one reset to Adwaita" {
  setup_ts
  theme_setup >/dev/null
  pack fluent
  GTK_THEME_GET=Fluent-Dark run theme_setup --check
  echo "$output"
  [[ $status -eq 0 && $output == *'theme pack: fluent'* ]]
  run theme_setup --check
  echo "$output"
  [[ $status -eq 2 && $output == *'desktop is on Adwaita'* ]]
}

@test "--check flags a patched login screen that no installed pack owns" {
  setup_ts
  theme_setup >/dev/null
  PACMAN_QKK=$PATCHED run theme_setup --check
  echo "$output"
  [[ $status -eq 2 && $output == *'no installed pack owns it'* ]]
  pack graphite 1
  PACMAN_QKK=$PATCHED GTK_THEME_GET=Graphite-Dark run theme_setup --check
  echo "$output"
  [[ $status -eq 0 && $output == *'login screen: graphite'* ]]
}
