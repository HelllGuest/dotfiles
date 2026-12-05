#!/usr/bin/env bats
# desktop/scripts/wallpaper.sh: desktop wallpaper (gsettings), login screen
# (gse-gdm-extension + locked greeter dconf keys) and the rotation timer.
# gsettings, sudo, dconf, systemctl, gnome-shell and git are stubs; system
# paths live under WALLPAPER_TEST_ROOT.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  W="$ROOT/desktop/scripts/wallpaper.sh"
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME
  export HOME="$T/home" XDG_CACHE_HOME="$T/cache" WALLPAPER_TEST_ROOT="$T/sys"
  export WALLPAPER_DIR="$HOME/Pictures/Wallpapers" GS="$T/gs" LOG="$T/log"
  mkdir -p "$T/bin" "$GS" "$WALLPAPER_DIR" "$WALLPAPER_TEST_ROOT/etc/dconf/profile"
  : >"$LOG"
  printf 'user-db:user\nsystem-db:gdm\n' >"$WALLPAPER_TEST_ROOT/etc/dconf/profile/gdm"
  # shellcheck source=../desktop/lib/gse-gdm.sh
  source "$ROOT/desktop/lib/gse-gdm.sh"

  cat >"$T/bin/gsettings" <<'EOF'
#!/bin/bash
case $1 in
  get) if [[ -f $GS/$3 ]]; then printf "'%s'\n" "$(cat "$GS/$3")"; else echo "''"; fi ;;
  set) printf '%s' "$4" >"$GS/$3" ;;
  *) exit 1 ;;
esac
EOF
  # Runs the command unprivileged (drops install's -o/-g root).
  cat >"$T/bin/sudo" <<'EOF'
#!/bin/bash
args=()
while (($#)); do
  case $1 in
    -o | -g) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
if [[ -n ${FAIL_SUDO_ON:-} && " ${args[*]} " == *"$FAIL_SUDO_ON"* ]]; then
  exit 1
fi
"${args[@]}"
EOF
  printf '#!/bin/sh\necho "dconf $*" >>"$LOG"\n' >"$T/bin/dconf"
  printf '#!/bin/sh\necho "systemctl $*" >>"$LOG"\n' >"$T/bin/systemctl"
  printf '#!/bin/sh\necho "GNOME Shell ${SHELL_VER:-51.1}"\n' >"$T/bin/gnome-shell"
  # A checkout already at the pin: rev-parse answers it, nothing is fetched.
  cat >"$T/bin/git" <<EOF
#!/bin/sh
case "\$*" in
  *rev-parse*) echo $GSE_GDM_PIN ;;
  *fetch*) echo "git fetch" >>"\$LOG" ;;
esac
EOF
  chmod +x "$T"/bin/*
  SRC="$XDG_CACHE_HOME/dotfiles/gse-gdm-extension"
  mkdir -p "$SRC/.git" "$SRC/src/v-45-46-47-48-49-50-51/schemas"
  printf '{\n  "uuid": "%s"\n}\n' "$GSE_GDM_UUID" >"$SRC/src/v-45-46-47-48-49-50-51/metadata.json"
  printf 'x' >"$SRC/src/v-45-46-47-48-49-50-51/schemas/gschemas.compiled"
  # The upstream line the startup patch anchors on.
  printf '    enable() {\n        this._starupPreparedId = Main.layoutManager.connect(emitSignal, () => this._applyMonitorSettings());\n    }\n' \
    >"$SRC/src/v-45-46-47-48-49-50-51/extension.js"
  EXT="$WALLPAPER_TEST_ROOT/usr/local/share/gnome-shell/extensions/$GSE_GDM_UUID"
  BG="$WALLPAPER_TEST_ROOT/usr/local/share/backgrounds/dotfiles"
  DB="$WALLPAPER_TEST_ROOT/etc/dconf/db/gdm.d"
}

wp() {
  PATH="$T/bin:$PATH" run bash "$W" "$@"
}

img() {
  mkdir -p "$(dirname "$1")"
  printf '%s' "${2:-img}" >"$1"
}

# login_img: the one login image in BG (fails when there are none or several).
login_img() {
  local -a imgs=("$BG"/login*)
  [[ ${#imgs[@]} -eq 1 && -f ${imgs[0]} ]] && printf '%s' "${imgs[0]}"
}

@test "set: desktop picture-uri and picture-uri-dark get the encoded file URI" {
  img "$T/My Pics/a b.png"
  wp set "$T/My Pics/a b.png"
  [[ $status -eq 0 ]]
  [[ $(cat "$GS/picture-uri") == "file://$T/My%20Pics/a%20b.png" ]]
  [[ $(cat "$GS/picture-uri-dark") == "file://$T/My%20Pics/a%20b.png" ]]
  [[ $(cat "$GS/picture-options") == zoom ]]
}

@test "set: a missing file or an unsupported type changes nothing" {
  img "$T/a.txt"
  wp set "$T/nope.png"
  [[ $status -ne 0 && $output == *"no such file"* ]]
  wp set "$T/a.txt"
  [[ $status -ne 0 && $output == *"unsupported image type"* ]]
  [[ ! -e $GS/picture-uri ]]
}

@test "next walks WALLPAPER_DIR in name order and wraps; skips non-images" {
  img "$WALLPAPER_DIR/b.jpg"
  img "$WALLPAPER_DIR/a.PNG"
  img "$WALLPAPER_DIR/sub/c.webp"
  img "$WALLPAPER_DIR/notes.txt"
  local want
  for want in a.PNG b.jpg sub/c.webp a.PNG; do
    wp next
    [[ $status -eq 0 ]]
    [[ $(cat "$GS/picture-uri") == "file://$WALLPAPER_DIR/$want" ]]
  done
}

@test "random never repeats the current image when there is another" {
  img "$WALLPAPER_DIR/a.jpg"
  img "$WALLPAPER_DIR/b.jpg"
  wp set "$WALLPAPER_DIR/a.jpg"
  local _
  for _ in 1 2 3 4 5 6; do
    cp "$GS/picture-uri" "$T/prev"
    wp random
    [[ $status -eq 0 ]]
    [[ $(cat "$GS/picture-uri") != "$(cat "$T/prev")" ]]
  done
}

@test "next with an empty folder fails" {
  wp next
  [[ $status -ne 0 && $output == *"no images"* ]]
}

@test "random with one image picks it; a missing folder is one error" {
  img "$WALLPAPER_DIR/only.png"
  wp random
  [[ $status -eq 0 && $(cat "$GS/picture-uri") == "file://$WALLPAPER_DIR/only.png" ]]
  WALLPAPER_DIR="$T/none" wp next
  [[ $status -ne 0 && $output == "wallpaper: no wallpaper folder: $T/none (set WALLPAPER_DIR)" ]]
}

@test "refuses to run as root" {
  unshare -r true 2>/dev/null || skip "no unprivileged user namespaces here"
  PATH="$T/bin:$PATH" run unshare -r bash "$W" status
  [[ $status -ne 0 && $output == *"not root"* ]]
}

@test "reset puts the solid colour back" {
  img "$T/a.png"
  wp set "$T/a.png"
  wp reset
  [[ $status -eq 0 ]]
  [[ -z $(cat "$GS/picture-uri") && -z $(cat "$GS/picture-uri-dark") ]]
  [[ $(cat "$GS/picture-options") == none && $(cat "$GS/primary-color") == '#2b2e30' ]]
}

@test "gdm: installs the extension, copies the image, writes locked greeter keys" {
  img "$T/login pic.JPG"
  wp gdm "$T/login pic.JPG"
  [[ $status -eq 0 ]]
  [[ -f $EXT/metadata.json && -f $EXT/schemas/gschemas.compiled && -e $EXT/.installed-by-dotfiles ]]
  local login
  login="$(login_img)"
  [[ $login == "$BG"/login-????????????.jpg ]]
  [[ $(stat -c %a "$EXT/extension.js") == 644 && $(stat -c %a "$login") == 644 ]]
  local f="$DB/50-wallpaper"
  grep -qxF "enabled-extensions=['$GSE_GDM_UUID']" "$f"
  grep -qx 'hide-gdm-extension-button=true' "$f"
  local n
  for n in 1 2 3 4; do
    grep -qxF "background-image-path-$n='file://$login'" "$f"
    grep -qxF "gradient-direction-$n='none'" "$f"
    grep -qxF "/org/gnome/shell/extensions/gdm-extension/gradient-direction-$n" "$DB/locks/50-wallpaper"
    grep -qxF "/org/gnome/shell/extensions/gdm-extension/background-image-path-$n" "$DB/locks/50-wallpaper"
  done
  grep -qx '/org/gnome/shell/enabled-extensions' "$DB/locks/50-wallpaper"
  grep -qx 'dconf update' "$LOG"
  # Keyfile must parse: every non-comment line is a section or key=value.
  run grep -vE '^(#|\[[a-z/-]+\]$|[a-z0-9-]+=.+$|$)' "$f"
  [[ $status -eq 1 ]]
}

@test "gdm: the installed extension also draws when enabled after startup; the cache stays upstream" {
  img "$T/a.png"
  wp gdm "$T/a.png"
  [[ $status -eq 0 ]]
  grep -A2 -F 'this._starupPreparedId = Main.layoutManager.connect' "$EXT/extension.js" \
    | grep -qF 'if (!Main.layoutManager._startingUp)'
  run grep -qF _startingUp "$SRC/src/v-45-46-47-48-49-50-51/extension.js"
  [[ $status -eq 1 ]]
}

@test "gdm refuses an extension.js without the startup anchor" {
  img "$T/a.png"
  printf 'changed\n' >"$SRC/src/v-45-46-47-48-49-50-51/extension.js"
  wp gdm "$T/a.png"
  [[ $status -ne 0 && $output == *"changed upstream"* ]]
  [[ ! -e $EXT && ! -e $DB/50-wallpaper ]]
}

@test "gdm refuses a checkout without the compiled schemas" {
  img "$T/a.png"
  rm "$SRC/src/v-45-46-47-48-49-50-51/schemas/gschemas.compiled"
  wp gdm "$T/a.png"
  [[ $status -ne 0 && $output == *"checkout lacks"* ]]
  [[ ! -e $EXT && ! -e $DB/50-wallpaper ]]
}

@test "a failed update keeps the previous login screen and extension" {
  img "$T/a.png" a
  img "$T/b.png" b
  wp gdm "$T/a.png"
  local before
  before="$(login_img)"
  FAIL_SUDO_ON="$T/b.png" wp gdm "$T/b.png"
  [[ $status -ne 0 ]]
  [[ $(login_img) == "$before" ]]
  grep -qF "background-image-path-1='file://$before'" "$DB/50-wallpaper"
  printf 'changed\n' >"$SRC/src/v-45-46-47-48-49-50-51/extension.js"
  wp gdm "$T/b.png"
  [[ $status -ne 0 && $(login_img) == "$before" ]]
  grep -qF _startingUp "$EXT/extension.js"
  [[ ! -e $WALLPAPER_TEST_ROOT/usr/local/share/gnome-shell/.dotfiles-gse-gdm.new ]]
}

@test "gdm: no image argument uses the desktop image; a second image replaces the first" {
  img "$T/a.png"
  img "$T/b.jpeg" b
  wp set "$T/a.png"
  wp gdm
  [[ $status -eq 0 && $(login_img) == *.png ]]
  wp gdm "$T/b.jpeg"
  [[ $status -eq 0 && $(login_img) == *.jpeg ]]
}

@test "gdm refuses a greeter profile without system-db:gdm, unsupported types, old shells" {
  img "$T/a.png"
  img "$T/a.jxl"
  printf 'user-db:x\nsystem-db:x\n' >"$WALLPAPER_TEST_ROOT/etc/dconf/profile/gdm"
  wp gdm "$T/a.png"
  [[ $status -ne 0 && $output == *"gdm-setup.sh"* ]]
  printf 'user-db:user\nsystem-db:gdm\n' >"$WALLPAPER_TEST_ROOT/etc/dconf/profile/gdm"
  wp gdm "$T/a.jxl"
  [[ $status -ne 0 && $output == *"unsupported image type"* ]]
  SHELL_VER=44.2 wp gdm "$T/a.png"
  [[ $status -ne 0 && $output == *"supports 45-51"* ]]
  [[ ! -e $DB/50-wallpaper && ! -e $EXT ]]
}

@test "set --gdm does desktop and login screen" {
  img "$T/a.png"
  wp set "$T/a.png" --gdm
  [[ $status -eq 0 ]]
  [[ $(cat "$GS/picture-uri") == "file://$T/a.png" && $(login_img) == *.png ]]
}

@test "set --gdm with a format the login screen cannot use leaves the desktop alone" {
  img "$T/a.jxl"
  wp set "$T/a.jxl" --gdm
  [[ $status -ne 0 && $output == *"unsupported image type"* ]]
  [[ ! -e $GS/picture-uri ]]
}

@test "gdm reset removes its files and the extension it installed" {
  img "$T/a.png"
  wp gdm "$T/a.png"
  wp gdm reset
  [[ $status -eq 0 ]]
  [[ ! -e $DB/50-wallpaper && ! -e $DB/locks/50-wallpaper && ! -e $BG && ! -e $EXT ]]
}

@test "gdm reset keeps an extension dotfiles did not install" {
  mkdir -p "$EXT"
  img "$T/a.png"
  wp gdm "$T/a.png"
  [[ $status -eq 0 && ! -e $EXT/.installed-by-dotfiles ]]
  wp gdm reset
  [[ $status -eq 0 && -d $EXT && $output == *"kept"* ]]
}

@test "gse-gdm on: the extension with its settings button, nothing locked; off removes it" {
  wp gse-gdm on
  [[ $status -eq 0 && -e $EXT/.installed-by-dotfiles ]]
  grep -qxF "enabled-extensions=['$GSE_GDM_UUID']" "$DB/40-gse-gdm"
  grep -qx 'hide-gdm-extension-button=false' "$DB/40-gse-gdm"
  [[ ! -e $DB/locks/40-gse-gdm ]]
  grep -qF _startingUp "$EXT/extension.js"
  wp gse-gdm off
  [[ $status -eq 0 && ! -e $DB/40-gse-gdm && ! -e $EXT ]]
  wp gse-gdm
  [[ $status -ne 0 && $output == *"usage: wallpaper gse-gdm on | off"* ]]
}

@test "the extension stays while either gse-gdm on or the login image uses it" {
  img "$T/a.png"
  wp gse-gdm on
  wp gdm "$T/a.png"
  wp gse-gdm off
  [[ $status -eq 0 && -d $EXT && $output == *"login screen image still uses it"* ]]
  wp gse-gdm on
  wp gdm reset
  [[ $status -eq 0 && -d $EXT && -e $DB/40-gse-gdm && ! -e $DB/50-wallpaper ]]
  wp gse-gdm off
  [[ ! -e $EXT ]]
}

@test "rotate on writes the units with interval, folder and script; off removes them" {
  # Several images: a reader that stops early must not fail the check (pipefail).
  local n
  for n in $(seq 1 50); do img "$WALLPAPER_DIR/$n.jpg"; done
  wp rotate on 15min
  [[ $status -eq 0 ]]
  local u="$HOME/.config/systemd/user"
  grep -qx 'OnActiveSec=15min' "$u/wallpaper-rotate.timer"
  grep -qx 'OnUnitActiveSec=15min' "$u/wallpaper-rotate.timer"
  grep -qxF "Environment=\"WALLPAPER_DIR=$WALLPAPER_DIR\"" "$u/wallpaper-rotate.service"
  grep -qxF "ExecStart=/usr/bin/bash \"$(readlink -f "$W")\" next" "$u/wallpaper-rotate.service"
  grep -qx 'systemctl --user enable wallpaper-rotate.timer' "$LOG"
  wp rotate off
  [[ $status -eq 0 && ! -e $u/wallpaper-rotate.timer && ! -e $u/wallpaper-rotate.service ]]
}

@test "rotate on/off leave hand-written units of the same name alone" {
  img "$WALLPAPER_DIR/a.jpg"
  local u="$HOME/.config/systemd/user"
  mkdir -p "$u"
  printf '[Timer]\nOnCalendar=daily\n' >"$u/wallpaper-rotate.timer"
  wp rotate off
  [[ $status -ne 0 && $output == *"not written by wallpaper rotate on"* ]]
  wp rotate on 15min
  [[ $status -ne 0 && ! -e $u/wallpaper-rotate.service ]]
  grep -qx 'OnCalendar=daily' "$u/wallpaper-rotate.timer"
  ! grep -q 'wallpaper-rotate' "$LOG"
}

@test "rotate on rejects a bad interval, an empty folder and unit-unsafe paths" {
  wp rotate on 5x
  [[ $status -ne 0 && $output == *"bad interval"* ]]
  wp rotate on 10min
  [[ $status -ne 0 && $output == *"no images"* ]]
  img "$T/we\$ird/a.jpg"
  wp rotate on 10min "$T/we\$ird"
  [[ $status -ne 0 && $output == *"not usable in a systemd unit"* ]]
  [[ ! -e $HOME/.config/systemd/user/wallpaper-rotate.timer ]]
}

@test "rotate on doubles % for systemd specifiers" {
  img "$T/100%/a.jpg"
  wp rotate on 1h "$T/100%"
  [[ $status -eq 0 ]]
  grep -qxF "Environment=\"WALLPAPER_DIR=$T/100%%\"" "$HOME/.config/systemd/user/wallpaper-rotate.service"
}

@test "status reports desktop, login screen and rotation" {
  img "$T/a.png"
  wp set "$T/a.png" --gdm
  wp status
  [[ $status -eq 0 ]]
  [[ $output == *"desktop:      $T/a.png"* && $output == *"login screen: $(login_img)"* && $output == *"rotation:     off"* ]]
}

@test "unknown command prints usage and exits 2" {
  wp frobnicate
  [[ $status -eq 2 && $output == *"wallpaper set IMAGE"* ]]
}
