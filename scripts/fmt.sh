#!/usr/bin/env bash
# fmt.sh — shfmt on changed shell scripts only (style lives in .editorconfig).
# The tree mixes 2- and 4-space indent; files are converted as they are touched.
#
#   fmt.sh [--check|--list] [--staged | --all | BASE]
#     (default)  rewrite changed files in place
#     --check    print a diff and exit 1 if any changed file is unformatted
#     --list     print the changed shell files, one per line
#     --staged   files in the index; --check reads their staged content, so a
#                partial `git add -p` is judged on what will be committed.
#                Otherwise: tracked files that differ from BASE (default HEAD)
#                in the working tree. Untracked files are left alone (stage a
#                new script with `git add` to include it).
#     --all      every tracked shell script (used by scripts/test-fmt-stable.sh)
#   The shfmt version is pinned in .shfmt-version (CI installs exactly that);
#   a different local version only warns, since its output may differ.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

usage() {
  sed -n '/^#   fmt.sh/,/^set /{/^set /d;s/^# \{0,1\}//p}' "$0" >&2
  exit 2
}

mode="write"
if [[ ${1:-} == --check || ${1:-} == --list ]]; then
  mode=${1#--}
  shift
fi
[[ $# -le 1 ]] || usage

# Must match the shell sections of .editorconfig (tests/fmt.bats covers
# one path per pattern, so a pattern added here without one there fails).
is_shell() {
  case $1 in
    *.sh | *.bats | ai/rules/bin/agentsync | ai/rules/git-hooks/* | stow/git/.config/git/templates/hooks/*) return 0 ;;
  esac
  return 1
}

# NUL-delimited via a temp file: no path quoting, and git errors are not lost
# inside a process substitution.
tmp="$(mktemp)"
trap 'rm -f -- "$tmp"' EXIT
staged=false
if [[ ${1:-} == --staged ]]; then
  staged=true
  git diff --cached --name-only -z --diff-filter=ACMR >"$tmp"
elif [[ ${1:-} == --all ]]; then
  git ls-files -z >"$tmp"
elif [[ ${1:-} == -* ]]; then
  usage
else
  base="${1:-HEAD}"
  git rev-parse --verify --quiet "$base^{commit}" >/dev/null \
    || {
      echo "fmt.sh: unknown base revision: $base" >&2
      exit 2
    }
  git diff --name-only -z --diff-filter=ACMR "$base" -- >"$tmp"
fi

files=()
while IFS= read -r -d '' f; do
  is_shell "$f" || continue
  # Staged entries are read from the index; the rest must exist on disk.
  [[ $staged == true || -f $f ]] && files+=("$f")
done <"$tmp"

if [[ $mode == list ]]; then
  [[ ${#files[@]} -eq 0 ]] || printf '%s\n' "${files[@]}"
  exit 0
fi
[[ ${#files[@]} -gt 0 ]] || exit 0

if ! command -v shfmt >/dev/null 2>&1; then
  echo "fmt.sh: shfmt is required (pacman -S shfmt)" >&2
  exit 1
fi
if [[ -f .shfmt-version ]]; then
  want="$(<.shfmt-version)"
  have="$(shfmt --version)"
  if [[ $have != "$want" ]]; then
    if [[ ${CI:-} == true ]]; then
      echo "fmt.sh: shfmt $have does not match pinned $want (.shfmt-version)" >&2
      exit 1
    fi
    echo "fmt.sh: warning: shfmt $have differs from pinned $want (.shfmt-version); CI may format differently" >&2
  fi
fi

if [[ $mode == check ]]; then
  rc=0
  if [[ $staged == true ]]; then
    for f in "${files[@]}"; do
      git show ":$f" | shfmt -d --filename="$f" || rc=1
    done
  else
    shfmt -d -- "${files[@]}" || rc=1
  fi
  if [[ $rc -ne 0 ]]; then
    echo "fmt.sh: run 'make fmt' to fix the files above" >&2
    exit 1
  fi
else
  on_disk=()
  for f in "${files[@]}"; do
    [[ -f $f ]] && on_disk+=("$f")
  done
  [[ ${#on_disk[@]} -eq 0 ]] || shfmt -w -- "${on_disk[@]}"
fi
