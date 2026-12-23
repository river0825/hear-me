#!/bin/bash
gh release view v0.4.0 -R river0825/hear-me --json tagName,isDraft,isPrerelease,publishedAt,targetCommitish,assets,body
echo
curl -fsSL https://api.github.com/repos/river0825/hear-me/releases/latest | grep -m1 tag_name
mkdir -p "$1"; cd "$1"
gh release download v0.4.0 -R river0825/hear-me --clobber
shasum -a 256 -c HearMe.zip.sha256
