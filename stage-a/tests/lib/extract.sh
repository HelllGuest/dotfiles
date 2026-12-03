#!/usr/bin/env bash
# extract.sh — slice shell source for tests that execute or inspect a block.
# Sourced by stage-a/tests/*.sh and the dotfiles tests (*.test.sh, *.bats).
#
# Both helpers fail closed: when the end of the block is not found they print
# nothing and return 1. An open-ended range would otherwise run on to EOF, and a
# test that executes the slice would run the rest of an installer on the host.
# Patterns are EREs read via ENVIRON (awk -v would rewrite their backslashes).

# extract_range FILE START END: the first line matching START through the next
# line matching END (inclusive), like sed -n '/START/,/END/p' but fail-closed.
extract_range() {
  _XS="$2" _XE="$3" awk '
    !f && $0 ~ ENVIRON["_XS"] { f = 1; b = $0 ORS; next }
    f { b = b $0 ORS; if ($0 ~ ENVIRON["_XE"]) { ok = 1; exit } }
    END { if (ok) printf "%s", b; else exit 1 }' "$1"
}

# extract_if_block FILE START: the first `if` line matching START (at any
# indent) through its `fi` at the same indent, so shfmt re-indenting the file
# does not change what is extracted.
extract_if_block() {
  _XS="$2" awk '
    !f && $0 ~ ENVIRON["_XS"] { f = 1; match($0, /^[[:space:]]*/); ind = substr($0, 1, RLENGTH); b = $0 ORS; next }
    f { b = b $0 ORS; if ($0 == ind "fi") { ok = 1; exit } }
    END { if (ok) printf "%s", b; else exit 1 }' "$1"
}
