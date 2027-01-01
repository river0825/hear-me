#!/bin/bash
# Tests for scripts/release-notes.sh and the task number check in scripts/check-public.sh.
# Works in a throwaway repository. Usage: scripts/test-release-notes.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/scripts" "$TMP/docs/releases"
cp "$HERE/release-notes.sh" "$HERE/check-public.sh" "$TMP/scripts/" || exit 1
git -C "$TMP" init -q
# Put together here so that this file passes the check itself.
TASK="Q""1234"
failed=0

expect() { # name, wanted exit code, command...
  local name="$1" want="$2" got; shift 2
  "$@" >"$TMP/out" 2>"$TMP/err"; got=$?
  if [ "$got" -eq "$want" ]; then echo "ok: $name"; else echo "FAIL: $name (exit $got, wanted $want)"; cat "$TMP/err"; failed=1; fi
}
contains() { # name, text
  if grep -qF -- "$2" "$TMP/out"; then echo "ok: $1"; else echo "FAIL: $1"; failed=1; fi
}
note() { printf '%s\n' "$1" > "$TMP/docs/releases/v9.9.9.md"; }
notes() { "$TMP/scripts/release-notes.sh" "$@"; }

expect "no notes file: refused" 1 notes v9.9.9
note ""
expect "empty notes: refused" 1 notes v9.9.9
note "- 修好按兩下會關掉的問題"
expect "plain notes: accepted" 0 notes v9.9.9
contains "the text is used" "- 修好按兩下會關掉的問題"
contains "how to install follows" "HearMe.app"
if grep -q "公證" "$TMP/out"; then echo "FAIL: claims notarization without --notarized"; failed=1; fi
expect "notarized build: accepted" 0 notes v9.9.9 --notarized
contains "says notarized" "公證"
note "- Fix panel ($TASK)"
expect "task number: refused" 1 notes v9.9.9
note "- Fix panel (74ec538)"
expect "commit number: refused" 1 notes v9.9.9
note "- Release evidence and read-back"
expect "internal wording: refused" 1 notes v9.9.9
note "- see /Users/someone/notes"
expect "local path: refused" 1 notes v9.9.9

rm -f "$TMP/docs/releases/v9.9.9.md"
echo "// see the design notes" > "$TMP/a.swift"
git -C "$TMP" add -A
expect "public check: clean tree passes" 0 "$TMP/scripts/check-public.sh"
echo "// wording from ($TASK)" > "$TMP/a.swift"
git -C "$TMP" add -A
expect "public check: task number in a file is refused" 1 "$TMP/scripts/check-public.sh"

[ "$failed" -eq 0 ] && echo "release notes tests passed"
exit "$failed"
