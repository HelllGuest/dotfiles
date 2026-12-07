#!/usr/bin/env bats
# filter-dock-favorites.sh: XDG dirs + only write when the list changes.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  H="$BATS_TEST_TMPDIR/home"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$H/.local/share/applications" "$T/usrlocal/applications" "$T/bin"
  touch "$H/.local/share/applications/home.desktop" "$T/usrlocal/applications/usrlocal.desktop"
  STATE="$T/favorites"
  LOG="$T/sets"
  export STATE LOG
  printf "['home.desktop', 'usrlocal.desktop', 'missing.desktop']\n" >"$STATE"
  cat >"$T/bin/gsettings" <<'GS'
#!/bin/sh
case "$1" in
  list-schemas) echo org.gnome.shell ;;
  get) cat "$STATE" ;;
  set) printf '%s\n' "$4" >"$STATE"; echo "$4" >>"$LOG" ;;
esac
GS
  chmod +x "$T/bin/gsettings"
}

run_filter() {
  env HOME="$H" XDG_DATA_HOME="$H/.local/share" XDG_DATA_DIRS="$T/usrlocal:/usr/share" \
    PATH="$T/bin:$PATH" bash "$ROOT/desktop/scripts/filter-dock-favorites.sh"
}

@test "filters missing apps and keeps XDG_DATA_DIRS apps" {
  run run_filter
  [ "$status" -eq 0 ]
  [[ $(cat "$STATE") == "['home.desktop','usrlocal.desktop']" ]]
  [ "$(wc -l <"$LOG")" -eq 1 ]
}

@test "does not write when the favorite list is unchanged" {
  run run_filter
  [ "$status" -eq 0 ]
  run run_filter
  [ "$status" -eq 0 ]
  [ "$(wc -l <"$LOG")" -eq 1 ]
}
