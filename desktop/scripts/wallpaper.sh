#!/usr/bin/env bash
# wallpaper.sh — desktop and GDM login screen wallpapers (shell alias: wallpaper).
#
#   wallpaper set IMAGE [--gdm]    desktop background (the lock screen follows it);
#                                  --gdm also puts IMAGE on the login screen
#   wallpaper next | random        desktop: next (name order) or a random image
#                                  from WALLPAPER_DIR (default ~/Pictures/Wallpapers)
#   wallpaper gdm [IMAGE]          login screen only (default: the desktop image)
#   wallpaper gdm reset            login screen back to the solid colour
#   wallpaper gse-gdm on | off     the login screen extension alone, with its own
#                                  settings button (theme-packs.sh gse-gdm)
#   wallpaper rotate on [INTERVAL] [DIR]   desktop rotation on a user timer
#                                  (default 30min; INTERVAL like 90s, 15min, 2h, 1d)
#   wallpaper rotate off
#   wallpaper reset                desktop back to the solid colour
#   wallpaper status
#
# Desktop: per-user gsettings, no root. Login screen: GNOME 45+ has no setting
# for it, so `gdm` installs the commit-pinned gse-gdm-extension and sets its
# background keys, locked, in the greeter's own dconf db (/etc/dconf/db/gdm.d,
# from desktop/scripts/gdm-setup.sh). `gse-gdm on` installs the same extension
# with its settings button shown and nothing locked; `gdm` keys take precedence.
# Upstream's install.sh is not used: it replaces the GDM dconf profile. No
# gnome-shell gresource is patched, so pacman upgrades keep it. The image is
# copied root-owned to /usr/local/share/backgrounds/dotfiles (the gdm user
# cannot read $HOME). Needs sudo; shows from the next GDM start.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
# shellcheck source=../lib/pinned-git.sh
source "$REPO_ROOT/desktop/lib/pinned-git.sh"
# shellcheck source=../lib/gse-gdm.sh
source "$REPO_ROOT/desktop/lib/gse-gdm.sh"

# The repo's solid background (desktop/gnome and system/gdm dconf).
SOLID_COLOR='#2b2e30'
WALLPAPER_DIR="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
# Formats GNOME's desktop background decodes (glycin).
DESKTOP_EXTS=(jpg jpeg png webp jxl avif)
# The greeter draws the extension's background through St (gdk-pixbuf).
GDM_EXTS=(jpg jpeg png)

BG_SCHEMA=org.gnome.desktop.background
# System paths; tests point WALLPAPER_TEST_ROOT at a scratch tree.
SYS="${WALLPAPER_TEST_ROOT:-}"
GDM_DCONF_DIR="$SYS/etc/dconf/db/gdm.d"
GDM_PROFILE="$SYS/etc/dconf/profile/gdm"
GDM_BG_DIR="$SYS/usr/local/share/backgrounds/dotfiles"
GDM_EXT_DIR="$SYS/usr/local/share/gnome-shell/extensions/$GSE_GDM_UUID"
GDM_DCONF_FILE="$GDM_DCONF_DIR/50-wallpaper"
GDM_LOCKS_FILE="$GDM_DCONF_DIR/locks/50-wallpaper"
GSE_DCONF_FILE="$GDM_DCONF_DIR/40-gse-gdm"
# Present when this script installed the extension: it is removed once neither
# `gdm` nor `gse-gdm on` uses it. One installed some other way stays.
GDM_EXT_MARK="$GDM_EXT_DIR/.installed-by-dotfiles"
# The new copy is staged beside, not inside, the extensions dir (same filesystem).
GDM_EXT_NEW="$SYS/usr/local/share/gnome-shell/.dotfiles-gse-gdm.new"
GSE_GDM_SRC="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/gse-gdm-extension"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
ROTATE_SERVICE="$UNIT_DIR/wallpaper-rotate.service"
ROTATE_TIMER="$UNIT_DIR/wallpaper-rotate.timer"

die() {
  echo "wallpaper: $*" >&2
  exit 1
}

usage() {
  sed -n '/^#   wallpaper set/,/^#   wallpaper status/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "$1 not found${2:+ ($2)}"
}

lower_ext() {
  local e=${1##*.}
  [[ $e != "$1" ]] || return 1
  printf '%s' "${e,,}"
}

# has_ext FILE EXT...: FILE's extension (any case) is one of EXT.
has_ext() {
  local f=$1 e x
  shift
  e="$(lower_ext "$f")" || return 1
  for x in "$@"; do
    [[ $e == "$x" ]] && return 0
  done
  return 1
}

# file_uri PATH: percent-encoded file:// URI (bytes outside the unreserved set).
file_uri() {
  local LC_ALL=C path=$1 out="" c i
  for ((i = 0; i < ${#path}; i++)); do
    c=${path:i:1}
    case $c in
      [A-Za-z0-9/._~-]) out+=$c ;;
      *) printf -v c '%%%02X' "'$c" && out+=$c ;;
    esac
  done
  printf 'file://%s' "$out"
}

# uri_path URI: the local path of a file:// URI ('' for anything else).
uri_path() {
  local u=$1
  [[ $u == file://* ]] || return 0
  u=${u#file://}
  printf '%b' "${u//%/\\x}"
}

# image_path FILE EXT...: absolute path of an existing image with an allowed extension.
image_path() {
  local f=$1 p
  shift
  p="$(realpath -e -- "$f" 2>/dev/null)" || die "no such file: $f"
  [[ -f $p && -r $p ]] || die "not a readable file: $f"
  has_ext "$p" "$@" || die "unsupported image type: $f (use: $*)"
  printf '%s' "$p"
}

gs() {
  need gsettings "glib2; needs a GNOME session"
  gsettings "$@"
}

desktop_current() {
  local v
  v="$(gs get "$BG_SCHEMA" picture-uri)"
  v=${v#\'}
  uri_path "${v%\'}"
}

desktop_set() {
  local p uri
  p="$(image_path "$1" "${DESKTOP_EXTS[@]}")"
  uri="$(file_uri "$p")"
  gs set "$BG_SCHEMA" picture-uri "$uri"
  gs set "$BG_SCHEMA" picture-uri-dark "$uri"
  gs set "$BG_SCHEMA" picture-options zoom
  echo "✓ desktop: $p"
}

desktop_reset() {
  gs set "$BG_SCHEMA" picture-uri ''
  gs set "$BG_SCHEMA" picture-uri-dark ''
  gs set "$BG_SCHEMA" picture-options none
  gs set "$BG_SCHEMA" color-shading-type solid
  gs set "$BG_SCHEMA" primary-color "$SOLID_COLOR"
  echo "✓ desktop: solid $SOLID_COLOR"
}

# list_images: the desktop images under WALLPAPER_DIR (an existing folder), in name order.
list_images() {
  local f
  while IFS= read -r -d '' f; do
    has_ext "$f" "${DESKTOP_EXTS[@]}" && printf '%s\0' "$f"
  done < <(find -L "$WALLPAPER_DIR" -maxdepth 3 -type f -print0 | sort -z)
}

# pick next|random: an image from WALLPAPER_DIR other than the current one when possible.
pick() {
  local mode=$1 cur i n
  local -a imgs
  [[ -d $WALLPAPER_DIR ]] || die "no wallpaper folder: $WALLPAPER_DIR (set WALLPAPER_DIR)"
  mapfile -d '' -t imgs < <(list_images)
  n=${#imgs[@]}
  ((n)) || die "no images (${DESKTOP_EXTS[*]}) in $WALLPAPER_DIR"
  cur="$(desktop_current)"
  if [[ $mode == next ]]; then
    for ((i = 0; i < n; i++)); do
      if [[ ${imgs[i]} == "$cur" ]]; then
        printf '%s' "${imgs[(i + 1) % n]}"
        return 0
      fi
    done
    printf '%s' "${imgs[0]}"
    return 0
  fi
  i=$((RANDOM % n))
  if ((n > 1)) && [[ ${imgs[i]} == "$cur" ]]; then
    i=$(((i + 1 + RANDOM % (n - 1)) % n))
  fi
  printf '%s' "${imgs[i]}"
}

# gse_gdm_source: the extension tree for the running GNOME Shell, fetched at the pin.
gse_gdm_source() {
  local out ver sub
  need gnome-shell
  out="$(gnome-shell --version 2>/dev/null)" || die "gnome-shell --version failed"
  [[ $out =~ ([0-9]+)\. ]] || die "cannot read the GNOME Shell version from: $out"
  ver=${BASH_REMATCH[1]}
  ((ver >= 45 && ver <= 51)) || die "GNOME Shell $ver: gse-gdm-extension @ ${GSE_GDM_PIN:0:12} supports 45-51"
  sub=src/v-45-46-47-48-49-50-51
  need git
  pinned_checkout "$GSE_GDM_URL" "$GSE_GDM_PIN" "$GSE_GDM_SRC" >&2 || die "could not fetch gse-gdm-extension"
  [[ -f $GSE_GDM_SRC/$sub/metadata.json && -f $GSE_GDM_SRC/$sub/schemas/gschemas.compiled ]] \
    || die "gse-gdm-extension checkout lacks $sub"
  grep -q "\"uuid\": \"$GSE_GDM_UUID\"" "$GSE_GDM_SRC/$sub/metadata.json" \
    || die "gse-gdm-extension UUID is not $GSE_GDM_UUID"
  printf '%s' "$GSE_GDM_SRC/$sub"
}

# gdm_keyfile URI: the greeter dconf keys (all four monitors gse-gdm handles).
gdm_keyfile() {
  local n
  printf '# Written by desktop/scripts/wallpaper.sh; undo: wallpaper gdm reset\n'
  printf "[org/gnome/shell]\nenabled-extensions=['%s']\n\n" "$GSE_GDM_UUID"
  printf '[org/gnome/shell/extensions/gdm-extension]\nhide-gdm-extension-button=true\n'
  for n in 1 2 3 4; do
    printf "background-image-path-%s='%s'\nbackground-size-%s='cover'\n" "$n" "$1" "$n"
    printf "primary-color-%s='%s'\nsecondary-color-%s='%s'\n" "$n" "$SOLID_COLOR" "$n" "$SOLID_COLOR"
    # 'none': with the default 'horizontal' St draws the colour, not the image (GNOME 51.2).
    printf "gradient-direction-%s='none'\n" "$n"
  done
}

# gdm_locks: the same keys, locked so the greeter's own user db cannot override them.
gdm_locks() {
  local n k
  printf '/org/gnome/shell/enabled-extensions\n'
  printf '/org/gnome/shell/extensions/gdm-extension/hide-gdm-extension-button\n'
  for n in 1 2 3 4; do
    for k in background-image-path background-size primary-color secondary-color gradient-direction; do
      printf '/org/gnome/shell/extensions/gdm-extension/%s-%s\n' "$k" "$n"
    done
  done
}

# Upstream draws the background on 'startup-complete' only, but GNOME Shell 50+
# can enable the extension after that signal (seen on 51.2: extension ACTIVE,
# nothing drawn). Patched copy: also draw at enable once startup is over.
GSE_GDM_ANCHOR='        this._starupPreparedId = Main.layoutManager.connect(emitSignal, () => this._applyMonitorSettings());'
GSE_GDM_PATCH='        // dotfiles wallpaper.sh: enabled after startup-complete (GNOME 50+), draw now.
        if (!Main.layoutManager._startingUp)
            this._applyMonitorSettings();'

# gse_gdm_patched SRC DEST: copy SRC to the new dir DEST with GSE_GDM_PATCH after
# the anchor line of extension.js (which must appear exactly once).
gse_gdm_patched() {
  local js n
  cp -rT -- "$1" "$2"
  js="$2/extension.js"
  n="$(grep -cxF -- "$GSE_GDM_ANCHOR" "$js" || true)"
  [[ $n == 1 ]] || die "gse-gdm-extension extension.js changed upstream (startup anchor found $n times); not installing"
  awk -v anchor="$GSE_GDM_ANCHOR" -v patch="$GSE_GDM_PATCH" \
    '{ print } $0 == anchor { print patch }' "$js" >"$js.new"
  mv -- "$js.new" "$js"
}

# sudo_write DEST: stdin to a root-owned 0644 file.
sudo_write() {
  local tmp
  tmp="$(mktemp)"
  cat >"$tmp"
  sudo install -D -m 0644 -o root -g root "$tmp" "$1" || {
    rm -f "$tmp"
    die "could not write $1"
  }
  rm -f "$tmp"
}

# gdm_ready: the greeter reads gdm.d (gdm-setup.sh's profile), sudo and dconf exist.
gdm_ready() {
  grep -qx 'system-db:gdm' "$GDM_PROFILE" 2>/dev/null \
    || die "$GDM_PROFILE has no system-db:gdm (another GDM tool replaced it?); run desktop/scripts/gdm-setup.sh first"
  need sudo
  need dconf
}

# ext_install: the patched extension, swapped in whole (a failed copy leaves the
# installed one as it was).
ext_install() {
  local src stage
  src="$(gse_gdm_source)"
  stage="$(mktemp -d)"
  # Expanded now: $stage is local, the trap runs at exit.
  # shellcheck disable=SC2064
  trap "rm -rf -- '$stage'" EXIT
  gse_gdm_patched "$src" "$stage/ext"
  # Ours when it is absent now or we installed it before.
  if [[ ! -d $GDM_EXT_DIR || -e $GDM_EXT_MARK ]]; then
    : >"$stage/ext/${GDM_EXT_MARK##*/}"
  fi
  echo "→ Installing $GSE_GDM_UUID @ ${GSE_GDM_PIN:0:12} (sudo)..."
  sudo rm -rf -- "$GDM_EXT_NEW"
  sudo mkdir -p -- "${GDM_EXT_DIR%/*}"
  sudo cp -rT --no-preserve=mode,ownership -- "$stage/ext" "$GDM_EXT_NEW"
  # Root's umask may be 077; the gdm user must read the extension.
  sudo chmod -R u=rwX,go=rX -- "$GDM_EXT_NEW"
  sudo rm -rf -- "$GDM_EXT_DIR"
  sudo mv -T -- "$GDM_EXT_NEW" "$GDM_EXT_DIR"
}

# ext_remove_unused: drop the extension once nothing of ours enables it.
ext_remove_unused() {
  [[ -e $GDM_DCONF_FILE || -e $GSE_DCONF_FILE ]] && return 0
  if [[ -e $GDM_EXT_MARK ]]; then
    sudo rm -rf -- "$GDM_EXT_DIR"
  elif [[ -d $GDM_EXT_DIR ]]; then
    echo "○ $GSE_GDM_UUID kept (not installed by dotfiles)"
  fi
}

gdm_set() {
  local p ext dest
  p="$(image_path "$1" "${GDM_EXTS[@]}")"
  ext="$(lower_ext "$p")"
  gdm_ready
  ext_install
  # Named by content: the keys switch to the new file only once it is in place,
  # and the old one goes only after that (a failure keeps the previous login screen).
  dest="$GDM_BG_DIR/login-$(sha256sum -- "$p" | cut -c1-12).$ext"
  sudo install -d -m 0755 -o root -g root "$GDM_BG_DIR"
  sudo install -m 0644 -o root -g root -- "$p" "$dest"
  gdm_keyfile "$(file_uri "$dest")" | sudo_write "$GDM_DCONF_FILE"
  gdm_locks | sudo_write "$GDM_LOCKS_FILE"
  sudo dconf update
  sudo find "$GDM_BG_DIR" -maxdepth 1 -type f -name 'login*' ! -name "${dest##*/}" -delete
  echo "✓ login screen: $p"
  echo "  shows from the next GDM start (log out, reboot, or: sudo systemctl restart gdm)"
}

gdm_reset() {
  need sudo
  need dconf
  sudo rm -f -- "$GDM_DCONF_FILE" "$GDM_LOCKS_FILE"
  ext_remove_unused
  sudo rm -rf -- "$GDM_BG_DIR"
  sudo dconf update
  echo "✓ login screen: solid $SOLID_COLOR (from the next GDM start)"
}

gse_gdm_on() {
  gdm_ready
  ext_install
  {
    printf '# Written by desktop/scripts/wallpaper.sh; undo: wallpaper gse-gdm off\n'
    printf "[org/gnome/shell]\nenabled-extensions=['%s']\n\n" "$GSE_GDM_UUID"
    printf '[org/gnome/shell/extensions/gdm-extension]\nhide-gdm-extension-button=false\n'
  } | sudo_write "$GSE_DCONF_FILE"
  sudo dconf update
  echo "✓ $GSE_GDM_UUID: on (its settings button shows on the login screen from the next GDM start)"
}

gse_gdm_off() {
  need sudo
  need dconf
  sudo rm -f -- "$GSE_DCONF_FILE"
  ext_remove_unused
  sudo dconf update
  echo "✓ $GSE_GDM_UUID: off"
  if [[ -e $GDM_DCONF_FILE ]]; then
    echo "  the login screen image still uses it (wallpaper gdm reset removes both)"
  fi
}

gdm_current() {
  local f
  [[ -f $GDM_DCONF_FILE ]] || return 0
  for f in "$GDM_BG_DIR"/login*; do
    [[ -f $f ]] && printf '%s' "$f" && return 0
  done
  printf 'missing image in %s' "$GDM_BG_DIR"
}

# unit_path PATH: PATH for a quoted unit-file value ("%" doubled); refuses
# characters that would need more escaping than that.
unit_path() {
  [[ $1 != *[[:cntrl:]\"\\\$]* ]] || die "path not usable in a systemd unit: $1"
  printf '%s' "${1//%/%%}"
}

# rotate_units_ours: die unless any existing rotate unit carries the header
# rotate_on writes (uninstall.sh matches the same string), so a hand-written
# unit of the same name is never overwritten or deleted.
rotate_units_ours() {
  local f
  for f in "$ROTATE_SERVICE" "$ROTATE_TIMER"; do
    if [[ -e $f || -L $f ]] && ! grep -qF 'desktop/scripts/wallpaper.sh' "$f" 2>/dev/null; then
      die "$f was not written by wallpaper rotate on; leaving it alone"
    fi
  done
}

rotate_on() {
  local interval=${1:-30min} dir=${2:-$WALLPAPER_DIR} u_dir u_script
  [[ $interval =~ ^[1-9][0-9]*(s|min|h|d)$ ]] || die "bad interval: $interval (like 90s, 15min, 2h, 1d)"
  dir="$(realpath -e -- "$dir" 2>/dev/null)" && [[ -d $dir ]] || die "no such folder: ${2:-$WALLPAPER_DIR}"
  local -a imgs
  mapfile -d '' -t imgs < <(WALLPAPER_DIR=$dir list_images)
  ((${#imgs[@]})) || die "no images (${DESKTOP_EXTS[*]}) in $dir"
  need systemctl
  rotate_units_ours
  u_dir="$(unit_path "$dir")"
  u_script="$(unit_path "$(readlink -f "${BASH_SOURCE[0]}")")"
  mkdir -p "$UNIT_DIR"
  cat >"$ROTATE_SERVICE" <<EOF
# Written by desktop/scripts/wallpaper.sh (wallpaper rotate on); undo: wallpaper rotate off
[Unit]
Description=Next desktop wallpaper (dotfiles wallpaper.sh)

[Service]
Type=oneshot
Environment="WALLPAPER_DIR=$u_dir"
ExecStart=/usr/bin/bash "$u_script" next
EOF
  cat >"$ROTATE_TIMER" <<EOF
# Written by desktop/scripts/wallpaper.sh (wallpaper rotate on); undo: wallpaper rotate off
[Unit]
Description=Rotate the desktop wallpaper every $interval

[Timer]
OnActiveSec=$interval
OnUnitActiveSec=$interval

[Install]
WantedBy=timers.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable wallpaper-rotate.timer
  systemctl --user restart wallpaper-rotate.timer
  echo "✓ rotation: every $interval from $dir"
}

rotate_off() {
  rotate_units_ours
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now wallpaper-rotate.timer 2>/dev/null || true
  fi
  rm -f -- "$ROTATE_SERVICE" "$ROTATE_TIMER"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload
  fi
  echo "✓ rotation: off"
}

status() {
  local cur gdm
  cur="$(desktop_current)"
  echo "desktop:      ${cur:-solid colour}"
  gdm="$(gdm_current)"
  echo "login screen: ${gdm:-solid colour}"
  if [[ -f $ROTATE_TIMER ]]; then
    echo "rotation:     $(sed -n 's/^Description=Rotate the desktop wallpaper //p' "$ROTATE_TIMER") ($(systemctl --user is-active wallpaper-rotate.timer 2>/dev/null || true))"
  else
    echo "rotation:     off"
  fi
  echo "folder:       $WALLPAPER_DIR"
}

main() {
  local cmd=${1:-status} img
  (($#)) && shift
  if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
    die "run as your desktop user, not root (sudo is used for the login screen only)"
  fi
  case $cmd in
    set)
      [[ $# -ge 1 && $# -le 2 ]] || die "usage: wallpaper set IMAGE [--gdm]"
      [[ $# -eq 1 || $2 == --gdm ]] || die "unknown option: $2"
      # A login screen format is checked before the desktop changes.
      if [[ $# -eq 2 ]]; then image_path "$1" "${GDM_EXTS[@]}" >/dev/null; fi
      desktop_set "$1"
      if [[ $# -eq 2 ]]; then gdm_set "$1"; fi
      ;;
    next | random)
      [[ $# -eq 0 ]] || die "usage: wallpaper $cmd"
      img="$(pick "$cmd")"
      desktop_set "$img"
      ;;
    gdm)
      [[ $# -le 1 ]] || die "usage: wallpaper gdm [IMAGE|reset]"
      if [[ ${1:-} == reset ]]; then
        gdm_reset
      else
        img=${1:-$(desktop_current)}
        [[ -n $img ]] || die "no desktop image set; name one: wallpaper gdm IMAGE"
        gdm_set "$img"
      fi
      ;;
    gse-gdm)
      case "$*" in
        on) gse_gdm_on ;;
        off) gse_gdm_off ;;
        *) die "usage: wallpaper gse-gdm on | off" ;;
      esac
      ;;
    rotate)
      case ${1:-} in
        on)
          [[ $# -le 3 ]] || die "usage: wallpaper rotate on [INTERVAL] [DIR]"
          rotate_on "${@:2}"
          ;;
        off) rotate_off ;;
        *) die "usage: wallpaper rotate on [INTERVAL] [DIR] | off" ;;
      esac
      ;;
    reset)
      desktop_reset
      ;;
    status) status ;;
    -h | --help | help) usage ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
