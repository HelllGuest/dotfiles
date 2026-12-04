#!/usr/bin/env bash
# desktop/scripts/wallpaper.sh end to end, in the Stage B guest (run from
# vm-stageb-guest.sh when STAGEB_WALLPAPER=1, from the repo copy, with sudo).
# Fetches gse-gdm-extension from GitHub and changes the guest's login screen
# (reset at the end). Informational: a failure is reported
# (DOTFILES_STAGEB_WALLPAPER) and never ends the Stage B run.
# gsettings needs a session bus; dconf read takes the db file directly.
set -uo pipefail

echo "=== wallpaper ==="
wp_fail=0
WP_DIR="$HOME/Pictures/Wallpapers"
mkdir -p "$WP_DIR"
cp stow/fastfetch/.config/fastfetch/logos/goku.png stow/fastfetch/.config/fastfetch/logos/gruvbox.png "$WP_DIR/"
wp() { WALLPAPER_DIR="$WP_DIR" dbus-run-session -- bash ./desktop/scripts/wallpaper.sh "$@"; }
wp_uri() { dconf read /org/gnome/desktop/background/picture-uri; }
wp_check() {
  if "${@:2}"; then
    echo "wallpaper $1: ok"
  else
    echo "wallpaper $1: FAILED"
    wp_fail=1
  fi
}
wp set "$WP_DIR/goku.png"
wp_check set [ "$(wp_uri)" = "'file://$WP_DIR/goku.png'" ]
wp next
wp_check next [ "$(wp_uri)" = "'file://$WP_DIR/gruvbox.png'" ]
# The timer's service runs in the user manager (its own bus): one tick moves on.
wp rotate on 1h
systemctl --user start wallpaper-rotate.service
wp_check "rotate tick" [ "$(wp_uri)" = "'file://$WP_DIR/goku.png'" ]
wp_check "rotate timer" systemctl --user is-active --quiet wallpaper-rotate.timer
wp rotate off
wp_check "rotate off" [ ! -e "$HOME/.config/systemd/user/wallpaper-rotate.timer" ]
wp gdm "$WP_DIR/gruvbox.png"
GDM_KEY=/org/gnome/shell/extensions/gdm-extension/background-image-path-1
# Named login-<sha256 prefix>.png; exactly one.
GDM_IMG="$(compgen -G '/usr/local/share/backgrounds/dotfiles/login-*.png')"
wp_check "gdm image" [ "$(printf '%s\n' "$GDM_IMG" | grep -c .)" = 1 ]
wp_check "gdm key" [ "$(DCONF_PROFILE=gdm dconf read "$GDM_KEY")" = "'file://$GDM_IMG'" ]
# GDM 49+ greets as a dynamic user (gdm-greeter-N): world-readable is what counts.
wp_check "gdm reads image" sudo -u nobody test -r "$GDM_IMG"
wp_check "gdm reads extension" sudo -u nobody test -r "/usr/local/share/gnome-shell/extensions/gdm-extension@pratap.fastmail.fm/metadata.json"
if [[ ${STAGEB_SCREENSHOT:-0} == 1 ]]; then
  sudo systemctl restart gdm
  # The host screendumps the greeter (vm-stageb-run.sh STAGEB_SCREENSHOT=1).
  echo DOTFILES_STAGEB_GDM_READY
  sleep 90
  greeter_pid="$(pgrep -n -f '^/usr/bin/gnome-shell' || true)"
  echo "greeter shell: pid=${greeter_pid:-none} user=$(ps -o user= -p "${greeter_pid:-1}" 2>/dev/null)"
  if [[ -n $greeter_pid ]]; then
    sudo cat "/proc/$greeter_pid/environ" | tr '\0' '\n' | grep -E '^(XDG_DATA_DIRS|DCONF_PROFILE|XDG_CURRENT_DESKTOP)=' | sed 's/^/  /'
  fi
  echo "greeter dconf (as the greeter sees it):"
  for k in /org/gnome/shell/enabled-extensions /org/gnome/shell/disable-user-extensions \
    /org/gnome/shell/disabled-extensions /org/gnome/shell/allow-extension-installation "$GDM_KEY"; do
    echo "  $k=$(sudo -u nobody env DCONF_PROFILE=gdm HOME=/nonexistent dconf read "$k")"
  done
  if [[ -n $greeter_pid ]]; then
    # The greeter's own session bus, as its (dynamic) uid.
    g_uid="$(ps -o uid= -p "$greeter_pid" | tr -d ' ')"
    g_gid="$(ps -o gid= -p "$greeter_pid" | tr -d ' ')"
    echo "greeter extension info:"
    sudo setpriv --reuid="$g_uid" --regid="$g_gid" --clear-groups \
      gdbus call --address "unix:path=/run/user/$g_uid/bus" --dest org.gnome.Shell \
      --object-path /org/gnome/Shell --method org.gnome.Shell.Extensions.GetExtensionInfo \
      gdm-extension@pratap.fastmail.fm 2>&1 | tr ',' '\n' | grep -E "'(state|error|path|enabled|hasPrefs)'" | sed 's/^/  /'
  fi
  if [[ -n $greeter_pid ]]; then
    # St draws background-image through gdk-pixbuf (glycin loaders): decode as both users.
    pixbuf_js="const P = imports.gi.GdkPixbuf.Pixbuf; try { const p = P.new_from_file('$GDM_IMG'); print('decoded ' + p.get_width() + 'x' + p.get_height()); } catch (e) { print('decode error: ' + e.message); }"
    echo "  pixbuf as $USER: $(gjs -c "$pixbuf_js" 2>&1 | tail -n 1)"
    echo "  pixbuf as greeter uid: $(sudo setpriv --reuid="$g_uid" --regid="$g_gid" --clear-groups env HOME=/tmp gjs -c "$pixbuf_js" 2>&1 | tail -n 3 | tr '\n' ' ')"
  fi
  echo "greeter shell log:"
  if [[ -n $greeter_pid ]]; then
    sudo journalctl -b --no-pager -o cat _PID="$greeter_pid" | tail -n 40 || true
  fi
fi
wp gdm reset
wp_check "gdm reset" test ! -e /etc/dconf/db/gdm.d/50-wallpaper -a ! -e /usr/local/share/backgrounds/dotfiles
wp gse-gdm on
wp_check "gse-gdm on" test -e /etc/dconf/db/gdm.d/40-gse-gdm
wp gse-gdm off
wp_check "gse-gdm off" test ! -e /etc/dconf/db/gdm.d/40-gse-gdm -a ! -e "/usr/local/share/gnome-shell/extensions/gdm-extension@pratap.fastmail.fm"
echo "DOTFILES_STAGEB_WALLPAPER=$( ((wp_fail)) && echo FAILED || echo ok)"
echo "=== end wallpaper ==="
