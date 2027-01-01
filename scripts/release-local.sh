#!/bin/zsh
# Publish a notarized Developer ID build from the dev Mac:
#   bundle (Developer ID, hardened runtime) → notarize + staple → zip + sha256 → GitHub Release vX.Y.Z.
# The Release is created before the tag reaches CI, and release.yml then leaves its assets alone.
# The notes are docs/releases/vX.Y.Z.md: written for users, committed before the release.
# A version with a dash (0.7.0-beta.1) is a test version: it may come from any pushed branch and is published as a
# prerelease, which neither the app's updater nor the "latest release" page ever offers.
# Usage: scripts/release-local.sh 0.2.0
set -euo pipefail
ROOT="$(builtin cd "$(dirname "$0")/.." && pwd)"
builtin cd "$ROOT"
VERSION="${1:?usage: $0 <version, e.g. 0.2.0>}"; VERSION="${VERSION#v}"; TAG="v$VERSION"
[[ -z "$(git status --porcelain)" ]] || { echo "working tree not clean; commit first" >&2; exit 1; }
git fetch -q --tags origin
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { echo "$TAG already exists" >&2; exit 1; }
KIND=(); FROM="origin/main"
[[ "$VERSION" == *-* ]] && { KIND=(--prerelease --latest=false); FROM="origin/$(git branch --show-current)"; }
[[ "$(git rev-parse HEAD)" == "$(git rev-parse "$FROM")" ]] || { echo "HEAD is not $FROM; push first" >&2; exit 1; }
LATEST="$(gh api repos/{owner}/{repo}/releases/latest --jq .tag_name)"
scripts/check-public.sh
NOTES="$(mktemp)"
scripts/release-notes.sh "$TAG" --notarized > "$NOTES"   # before the long build, so that missing notes stop it early

HEARME_VERSION="$VERSION" HEARME_BUILD="$(date +%Y%m%d%H%M)" scripts/bundle.sh
SIG="$(codesign -dv --verbose=2 build/HearMe.app 2>&1 || true)"
[[ "$SIG" == *"Authority=Developer ID Application"* ]] || { echo "not signed with Developer ID; refusing to publish" >&2; exit 1; }
scripts/notarize.sh

rm -f build/HearMe.zip build/HearMe.zip.sha256
ditto -c -k --keepParent build/HearMe.app build/HearMe.zip
(builtin cd build && shasum -a 256 HearMe.zip | tee HearMe.zip.sha256)

gh release create "$TAG" build/HearMe.zip build/HearMe.zip.sha256 --target "$(git rev-parse HEAD)" \
  --title "Hear Me $TAG$([[ "$VERSION" == *-* ]] && echo "（測試版）")" --notes-file "$NOTES" "${KIND[@]}"
rm -f "$NOTES"
if [[ "$VERSION" == *-* ]]; then
  # Hidden again at once when users would be given it after all.
  NOW="$(gh api repos/{owner}/{repo}/releases/latest --jq .tag_name)"
  [[ "$NOW" == "$LATEST" ]] || { gh release edit "$TAG" --draft; echo "the latest release became $NOW; $TAG is a draft now" >&2; exit 1; }
  echo "latest is still $LATEST"
fi
git fetch -q --tags origin
gh release view "$TAG" --json url,assets --jq '.url, (.assets[] | "\(.name) \(.size) bytes")'
