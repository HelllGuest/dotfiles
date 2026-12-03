#!/usr/bin/env bats
# First-boot files that block stow are cleared before stowing: unmodified
# /etc/skel copies and the Stage A starship.toml / ~/.zshrc seeds.
# shellcheck disable=SC2016  # single quotes hold literal shell lines

setup() {
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  # shellcheck source=../provision/lib/skel.sh
  source "$ROOT/provision/lib/skel.sh"
  STOW="$T/stow"
  mkdir -p "$STOW/zsh" "$STOW/starship/.config"
  : >"$STOW/zsh/.zshrc"
  : >"$STOW/starship/.config/starship.toml"
  HOME="$T/home"
  mkdir -p "$HOME/.config"
  # Exactly what Stage A writes (tee heredoc / printf + tee -a).
  printf '%s\n' '# t14s default — customize after first boot' 'add_newline = false' >"$HOME/.config/starship.toml"
  printf '%s\n' 'eval "$(starship init zsh)"' >"$HOME/.zshrc"
}

@test "install.sh and stow-only.sh clear the seeds before stowing" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q '^[[:space:]]*remove_stage_a_seeds "\$PWD/stow"' <(stageb_source "$ROOT")
  grep -q '^[[:space:]]*remove_stage_a_seeds "\$PWD/stow"' "$ROOT/stow-only.sh"
}

@test "install.sh and stow-only.sh drop app first-launch templates before stowing" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q '^[[:space:]]*remove_app_templates "\$PWD/stow"' <(stageb_source "$ROOT")
  grep -q '^[[:space:]]*remove_app_templates "\$PWD/stow"' "$ROOT/stow-only.sh"
}

@test "a comment-only Ghostty config.ghostty template is removed" {
  mkdir -p "$STOW/ghostty/.config/ghostty" "$HOME/.config/ghostty"
  : >"$STOW/ghostty/.config/ghostty/config"
  printf '# This is the configuration file for Ghostty.\n#\n\n  # indented comment\n' >"$HOME/.config/ghostty/config.ghostty"
  remove_app_templates "$STOW" >/dev/null
  [[ ! -e $HOME/.config/ghostty/config.ghostty ]]
}

@test "a config.ghostty with settings stays" {
  mkdir -p "$STOW/ghostty/.config/ghostty" "$HOME/.config/ghostty"
  : >"$STOW/ghostty/.config/ghostty/config"
  printf '# mine\nfont-size = 14\n' >"$HOME/.config/ghostty/config.ghostty"
  remove_app_templates "$STOW" >/dev/null
  [[ -f $HOME/.config/ghostty/config.ghostty ]]
}

@test "the Ghostty template stays when the ghostty package is not stowed" {
  mkdir -p "$HOME/.config/ghostty"
  printf '# template\n' >"$HOME/.config/ghostty/config.ghostty"
  remove_app_templates "$STOW" >/dev/null
  [[ -f $HOME/.config/ghostty/config.ghostty ]]
}

@test "the seeds match what Stage A writes" {
  # The chroot code is the entry script plus its stages (lib/chroot/, when split).
  local dir="${STAGE_A_DIR:-${T14S_INSTALLER_DIR:-$ROOT/stage-a}}" inst
  inst=("$dir/lib/80-chroot-setup.sh")
  [[ -f ${inst[0]} ]] || skip "no Stage A checkout at $dir"
  [[ -d $dir/lib/chroot ]] && inst+=("$dir"/lib/chroot/*.sh)
  # On failure: the Stage A seed changed, update remove_stage_a_seeds.
  grep -qxF '# t14s default — customize after first boot' "${inst[@]}"
  grep -qF "'eval \"\$(starship init zsh)\"'" "${inst[@]}"
}

@test "pure seeds are removed without creating .zshrc.local" {
  remove_stage_a_seeds "$STOW" >/dev/null
  [[ ! -e $HOME/.zshrc && ! -e $HOME/.config/starship.toml ]]
  [[ ! -e $HOME/.zshrc.local ]]
}

@test "lines appended to the seeded .zshrc move to .zshrc.local" {
  # As on the T14s: a PATH export.
  echo 'export PATH="$HOME/.local/bin:$PATH"' >>"$HOME/.zshrc"
  remove_stage_a_seeds "$STOW" >/dev/null
  [[ ! -e $HOME/.zshrc ]]
  grep -qxF 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.zshrc.local"
  run grep -qF 'starship init' "$HOME/.zshrc.local"
  [[ $status -eq 1 ]]
}

@test "an edited starship.toml and a user's own .zshrc are left alone" {
  echo 'format = "$all"' >>"$HOME/.config/starship.toml"
  printf '%s\n' 'source ~/.oh-my-zsh/oh-my-zsh.sh' 'eval "$(starship init zsh)"' >"$HOME/.zshrc"
  remove_stage_a_seeds "$STOW" >/dev/null
  [[ -f $HOME/.config/starship.toml && -f $HOME/.zshrc ]]
}

@test "already stowed symlinks are never touched" {
  rm "$HOME/.zshrc"
  ln -s "$STOW/zsh/.zshrc" "$HOME/.zshrc"
  remove_stage_a_seeds "$STOW" >/dev/null
  [[ -L $HOME/.zshrc ]]
}

@test "nothing is removed without a stow package to replace it" {
  remove_stage_a_seeds "$T/empty" >/dev/null
  [[ -f $HOME/.zshrc && -f $HOME/.config/starship.toml ]]
}

@test "an unmodified /etc/skel copy is removed, an edited one kept" {
  SKEL_DIR="$T/skel"
  mkdir -p "$SKEL_DIR" "$STOW/bash"
  echo skel >"$SKEL_DIR/.bashrc"
  : >"$STOW/bash/.bashrc"
  cp "$SKEL_DIR/.bashrc" "$HOME/.bashrc"
  remove_unmodified_skel "$STOW" >/dev/null
  [[ ! -e $HOME/.bashrc ]]
  echo mine >"$HOME/.bashrc"
  remove_unmodified_skel "$STOW" >/dev/null
  [[ -f $HOME/.bashrc ]]
}
