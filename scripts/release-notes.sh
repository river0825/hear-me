#!/bin/bash
# Print the public release notes: docs/releases/<tag>.md, written by hand for users, plus how to install.
# Commit titles are never used. Refuses notes that are missing, empty or carry internal wording.
# Usage: scripts/release-notes.sh v0.6.3 [--notarized]
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="${1:?usage: $0 <tag, e.g. v0.6.3> [--notarized]}"
FILE="docs/releases/$TAG.md"

[ -f "$FILE" ] && grep -q '[^[:space:]]' "$FILE" || { echo "write $FILE first: what changes for users, in plain words" >&2; exit 1; }

# Task numbers, commit numbers, local paths, and words that only mean something to the people building the app.
INTERNAL='(^|[^A-Za-z0-9])Q[0-9]{4}([^0-9]|$)|\([0-9a-f]{7,40}\)|/(Users|home)/|evidence|read-?back|discord|artifact|worktree|STATUS|(^|[^A-Za-z])CEO([^A-Za-z]|$)'
FOUND="$(grep -niE "$INTERNAL" "$FILE" | cut -d: -f1 | tr '\n' ' ' || true)"
[ -z "$FOUND" ] || { echo "internal wording in $FILE, line: $FOUND" >&2; exit 1; }

SIGNED=""
[ "${2:-}" = "--notarized" ] && SIGNED="Apple Developer ID 簽章並經 Apple 公證。"
cat "$FILE"
echo
echo "macOS 26+、Apple Silicon。${SIGNED}解開 HearMe.zip 後把 HearMe.app 放到「應用程式」再開啟；第一次會要「輔助使用」與「麥克風」權限。之後的版本從選單「有新版本…下載並安裝」更新。"
