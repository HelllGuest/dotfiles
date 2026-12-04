#!/usr/bin/env bats
# zsh is the login shell and starts fast: compinit once (deferred, dump kept
# fresh), static tool inits cached, no duplicate fnm, no per-start forks.

setup() {
  command -v zsh >/dev/null || skip "zsh not installed"
  # Scripts resolve XDG_*_HOME before $HOME: drop the session's values so a
  # fake HOME is honored (otherwise they write into the real ~/.config).
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  P="$ROOT/stow/zsh/.zsh-plugins"
  Z="$ROOT/stow/zsh/.zshrc"
  T="$BATS_TEST_TMPDIR"
}

# Code without comments.
code() { sed 's/#.*//' "$P" "$Z"; }

# helpers: _zsh_cache_dir= through the second top-level `}` (_zsh_cache_eval and
# _dot_compinit). Fails closed: without that end, the rest of .zsh-plugins
# (zinit clone, plugin loads) would run in the test.
helpers() {
  awk '/^_zsh_cache_dir=/ { f = 1 } f { b = b $0 ORS } f && /^}$/ { n++ }
    n == 2 { ok = 1; exit } END { if (ok) printf "%s", b; else exit 1 }' "$P"
}

# A tool whose init counts its runs ($T/runs) and how often it was sourced.
setup_tool() {
  mkdir -p "$T/bin"
  cat >"$T/bin/tool" <<EOF
#!/bin/sh
echo run >>"$T/runs"
echo 'TOOL_LOADED=\$((\${TOOL_LOADED:-0}+1))'
EOF
  chmod +x "$T/bin/tool"
  H="$(helpers)"
}
cached_tool() {
  XDG_CACHE_HOME="$T/cache" PATH="$T/bin:$PATH" zsh -f -c "$H
_zsh_cache_eval tool tool init; print \$TOOL_LOADED"
}
runs() { wc -l <"$T/runs"; }

# compinit stub: logs its arguments and creates the dump.
cinit() {
  [[ -e $T/compinit-stub ]] || cat >"$T/compinit-stub" <<'EOF'
compinit() { print -r -- "compinit $*" >>"$LOG"; [[ -s ${@[-1]} ]] || print x >"${@[-1]}"; }
EOF
  mkdir -p "$T/zd"
  : >"$T/cinit.log"
  LOG="$T/cinit.log" ZDOTDIR="$T/zd" zsh -f -c "source $T/compinit-stub; autoload() { :; }; $(helpers)
_dot_compinit"
  cat "$T/cinit.log"
}

@test "zsh files parse" {
  zsh -n "$P"
  zsh -n "$Z"
}

@test "compinit runs once (_dot_compinit), not also via zicompinit" {
  [[ $(code | grep -c 'compinit -C -i') -eq 1 ]]
  [[ $(code | grep -c zicompinit) -eq 0 ]]
}

@test "fnm env is evaluated once" {
  [[ $(code | grep -c 'fnm env') -eq 1 ]]
}

@test "static tool inits are cached" {
  local t c
  c="$(code)"
  for t in starship fzf atuin zoxide direnv uv; do
    grep -q "_zsh_cache_eval $t " <<<"$c" || {
      echo "$t init is not cached (_zsh_cache_eval)"
      return 1
    }
  done
  run grep -E 'eval "\$\((starship|atuin|zoxide|direnv|uv) ' <<<"$c"
  echo "uncached: $output"
  [[ $status -eq 1 ]]
}

@test "no per-start mkdir/dirname forks (only the one-time zinit clone)" {
  run bash -c 'grep -F "mkdir -p \"\$(dirname" | grep -v ZINIT_HOME' <<<"$(code)"
  echo "$output"
  [[ -z $output ]]
}

@test "deferred compinit queues compdef calls made at load (uv/zoxide)" {
  grep -qF '|| compdef() { ZINIT_COMPDEF_REPLAY+=' "$P"
}

@test "install.sh makes zsh the login shell and check.sh verifies it" {
  # shellcheck source=lib/stageb.sh
  source "$ROOT/tests/lib/stageb.sh"
  grep -q 'zsh login shell' <(stageb_source "$ROOT")
  grep -q -- '--- Login shell ---' "$ROOT/scripts/check.sh" "$ROOT"/scripts/check.d/*.sh
}

@test "cache and zcompile writes go through a per-process temp file" {
  # Concurrent shells must never read a half-written file.
  grep -q 'local tmp="$cache.$$.tmp"' "$P"
  grep -q 'zcompile -R -- "$dump.$$.zwc" "$dump" && mv -f' "$P"
}

@test "_zsh_cache_eval caches on first use and reuses the cache" {
  setup_tool
  [[ $(cached_tool) == 1 ]]
  [[ $(cached_tool) == 1 ]]
  [[ $(runs) -eq 1 ]]
}

@test "_zsh_cache_eval regenerates the cache when the binary changes" {
  setup_tool
  cached_tool >/dev/null
  touch -d '1 hour ago' "$T/cache/zsh/init/tool.zsh"
  cached_tool >/dev/null
  [[ $(runs) -eq 2 ]]
}

@test "_zsh_cache_eval leaves no empty cache when the init fails" {
  setup_tool
  printf '#!/bin/sh\nexit 1\n' >"$T/bin/tool"
  [[ $(cached_tool) == "" ]]
  [[ ! -e $T/cache/zsh/init/tool.zsh ]]
}

@test "_zsh_cache_eval leaves no empty cache when the init prints nothing" {
  setup_tool
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/tool"
  [[ $(cached_tool) == "" ]]
  [[ ! -e $T/cache/zsh/init/tool.zsh ]]
}

@test "_zsh_cache_eval is a no-op for an absent tool" {
  H="$(helpers)"
  [[ $(XDG_CACHE_HOME="$T/cache" zsh -f -c "$H
_zsh_cache_eval absent no-such-tool-xyz init; print ok") == ok ]]
}

@test "_dot_compinit: missing or day-old dump gets a full run, fresh dump -C" {
  run cinit
  echo "$output"
  [[ $output == 'compinit -i -d '* ]]
  run cinit
  echo "$output"
  [[ $output == 'compinit -C -i -d '* ]]
  touch -d '3 days ago' "$T/zd/.zcompdump"
  run cinit
  echo "$output"
  [[ $output == 'compinit -i -d '* ]]
  # The full run refreshes the dump's mtime, or every start stays on the slow path.
  [[ -n $(find "$T/zd/.zcompdump" -mmin -5) ]]
}

@test "interactive zsh starts within 250 ms" {
  [[ "$(readlink -f "$HOME/.zshrc" 2>/dev/null)" == "$Z" ]] \
    || skip "this checkout is not the stowed ~/.zshrc"
  local best=99999 s e ms
  for _ in 1 2 3 4 5; do
    s=$(date +%s%N)
    zsh -i -c exit >/dev/null 2>&1
    e=$(date +%s%N)
    ms=$(((e - s) / 1000000))
    ((ms < best)) && best=$ms
  done
  echo "zsh interactive startup: ${best} ms"
  ((best < 250))
}

# rice-theme's palette copy follows starship.toml edits from the prompt hook, in
# zsh and bash: registered once, keeps the previous command's status, no temp left.
@test "an edited starship.toml reaches the rice palette copy on the next prompt" {
  local sh out
  mkdir -p "$T/c" "$T/s/dotfiles/theme"
  cp "$ROOT/stow/starship/.config/starship.toml" "$T/c/"
  echo secops >"$T/s/dotfiles/theme/starship"
  for sh in zsh bash; do
    out="$(XDG_CONFIG_HOME="$T/c" XDG_STATE_HOME="$T/s" HOME="$T" "$sh" -c '
      [[ -n ${ZSH_VERSION:-} ]] && autoload -Uz add-zsh-hook
      [[ -n ${BASH_VERSION:-} ]] && shopt -s expand_aliases
      # The interactive aliases (.shell-aliases) are loaded first in real shells.
      alias mv="mv -iv" rm="rm -Iv" mkdir="mkdir -pv"
      source "$1" >/dev/null 2>&1
      touch -d "1 hour ago" "$STARSHIP_CONFIG"
      echo "# edited" >>"$XDG_CONFIG_HOME/starship.toml"
      false
      _rice_starship_refresh >"$HOME/refresh.out" 2>&1
      echo "rc=$?"
      [[ -s $HOME/refresh.out ]] && { echo "noisy:"; cat "$HOME/refresh.out"; }
      tail -n 1 "$STARSHIP_CONFIG"
      grep "^palette" "$STARSHIP_CONFIG"
      ls "${STARSHIP_CONFIG%/*}" | grep -c "starship\.toml\." || true
      if [[ -n ${ZSH_VERSION:-} ]]; then
        print -l -- $precmd_functions
      else
        source "$1" >/dev/null 2>&1
        PROMPT_COMMAND=(x "$PROMPT_COMMAND")
        source "$1" >/dev/null 2>&1
        printf "%s\n" "${PROMPT_COMMAND[@]}"
      fi | grep -c _rice_starship_refresh' _ "$ROOT/stow/zsh/.shell-functions")"
    # rc kept; edit copied; palette kept; no temp file left; hooked exactly once
    # (bash: re-sourced, also after the string moved into an array).
    [[ $out != *noisy:* && $out == *"rc=1"*"# edited"*"palette = 'secops'"$'\n'"0"$'\n'"1" ]] || {
      echo "$sh: $out"
      return 1
    }
    sed -i '$d' "$T/c/starship.toml"
  done
}
