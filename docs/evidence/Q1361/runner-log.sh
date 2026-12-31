#!/bin/bash
# Print a GitHub run's job conclusions, then what the driver printed in each job that finished.
# The exit code is this script's: the driver itself reports PASS/FAIL per line and no exit code.
# Cancelled jobs have no log on GitHub; they are listed and skipped.
# Usage: runner-log.sh <run id>
set -euo pipefail
repo=river0825/hear-me
gh run view "$1" -R "$repo" --json headSha,displayTitle,jobs \
  --jq '"\(.headSha) \(.displayTitle)", (.jobs[] | "\(.name): \(.conclusion)")'
jobs="$(gh run view "$1" -R "$repo" --json jobs --jq '.jobs[] | select(.conclusion == "success") | .databaseId')"
for job in $jobs; do
  gh api "repos/$repo/actions/jobs/$job" --jq '"\n== \(.name)"'
  log="$(gh api "repos/$repo/actions/jobs/$job/logs" --allow-escape-sequences | LC_ALL=C tr -d '\033')"
  grep -aE "Z +[0-9]+\.[0-9]+ (PASS|FAIL|HearMe pid|CONTROL|entry|menu)" <<<"$log" || echo "(no driver output in this job)"
done
