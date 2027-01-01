#!/bin/bash
# This repository is public. Fail when a tracked file does not belong in it:
#   1. anything under docs/evidence/ (evidence stays on the developer's machine);
#   2. a home folder path with a real user name (placeholders and the CI runner are allowed);
#   3. a link to a private chat channel, webhook or shared page;
#   4. an internal task number (text files only).
# It checks file names and text only: names, dictated sentences and screenshots need a human look.
# Findings are printed as file:line, without the matching text, because CI logs are public too.
# Usage: scripts/check-public.sh   (checks the git index, so `git add` first)
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.." || exit 2
git rev-parse --is-inside-work-tree >/dev/null || exit 2

ALLOWED_USERS='someone|runner|Shared'
failed=0

report() { # title, findings
  [ -n "$2" ] || return 0
  echo "FAIL: $1" >&2
  printf '%s\n' "$2" | sed 's/^/  /' >&2
  failed=1
}

# search <extended regex> [-I] -> "file:line:match" lines; -I skips binary files.
# git grep exits 1 for "no match", 2+ is a real error.
search() {
  git grep --cached "${2:--a}" -n -o -E -e "$1"
  local code=$?
  [ "$code" -le 1 ] || { echo "git grep failed ($code)" >&2; return 2; }
}

# -z: without it git quotes names with non-ASCII characters and the match below would miss them.
tracked="$(git ls-files -z | tr '\0' '\n')" || exit 2
report "files under docs/evidence/" "$(printf '%s\n' "$tracked" | grep -iE '^docs/evidence(/|$)')"

homes="$(search '(^|[^A-Za-z0-9])/(Users|home)/[A-Za-z0-9._-]+')" || exit 2
report "home folder path with a user name" \
  "$(printf '%s\n' "$homes" | grep -vE "/(Users|home)/($ALLOWED_USERS)$" | grep . | cut -d: -f1,2 | sort -u)"

links="$(search '(claude[.]ai/(artifact|public|share|code)|discord(app)?[.]com/(channels|api/webhooks)|hooks[.]slack[.]com)')" || exit 2
report "link to a private channel, webhook or page" "$(printf '%s\n' "$links" | grep . | cut -d: -f1,2 | sort -u)"

tasks="$(search '(^|[^A-Za-z0-9])Q[0-9]{4}([^0-9]|$)' -I)" || exit 2
report "internal task number" "$(printf '%s\n' "$tasks" | grep . | cut -d: -f1,2 | sort -u)"

[ "$failed" -eq 0 ] || { echo "Move these out of the repository; see CLAUDE.md." >&2; exit 1; }
echo "public check passed: $(printf '%s\n' "$tracked" | wc -l | tr -d ' ') files"
