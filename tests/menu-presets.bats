#!/usr/bin/env bats
# Menu preset audit: every install.sh choice selects the documented sections.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  IR="$T/repo"
  mkdir -p "$IR/provision/lib" "$IR/provision/steps" "$T/bin" "$T/home"
  cp "$ROOT/install.sh" "$IR/"
  cp "$ROOT"/provision/lib/{install-steps,progress,ui-menu,no-ai}.sh "$IR/provision/lib/"
  cat >"$IR/provision/steps/99-rec.sh" <<'EOF'
printf 'SECTIONS=<%s> CONFIGURE=<%s>\n' \
  "$(printf '%s' "${INSTALL_SECTIONS:-}" | tr '\n' ',')" "${CONFIGURE:-}"
EOF
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/sudo"
  chmod +x "$T/bin/sudo"
}

# menu N: pick preset N from the plain menu and return its recorded output.
menu() {
  (cd "$IR" && printf '%s\n' "$1" \
    | env HOME="$T/home" PATH="$T/bin:$PATH" INSTALL_UI=plain \
      XDG_STATE_HOME="$T/state" bash install.sh --menu 2>&1)
}

@test "full preset runs the default sections (no explicit list)" {
  run menu 2
  [[ $output == *'SECTIONS=<>'* ]]
}

@test "core preset runs packages profile stow shell dev check" {
  run menu 3
  [[ $output == *'SECTIONS=<packages,profile,stow,shell,dev,check>'* ]]
}

@test "minimal shell preset runs only zsh" {
  run menu 4
  [[ $output == *'SECTIONS=<zsh>'* ]]
}

@test "desktop preset runs stow desktop dev check" {
  run menu 5
  [[ $output == *'SECTIONS=<stow,desktop,dev,check>'* ]]
}

@test "AI preset runs aur ai check" {
  run menu 6
  [[ $output == *'SECTIONS=<aur,ai,check>'* ]]
}

@test "health-check preset runs only check" {
  run menu 8
  [[ $output == *'SECTIONS=<check>'* ]]
}

@test "quit preset installs nothing" {
  run menu 9
  [[ $output == *'Installation cancelled.'* && $output != *'SECTIONS='* ]]
}
