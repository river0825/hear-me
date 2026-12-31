#!/bin/bash
# Download the published release and check it. Usage: readback.sh <version> <empty folder>
set -euo pipefail
version="$1"; dir="$2"
mkdir -p "$dir"
builtin cd "$dir"
gh release download "v$version" -R river0825/hear-me
shasum -a 256 -c HearMe.zip.sha256
ditto -x -k HearMe.zip .
xattr -w com.apple.quarantine "0083;00000000;Safari;" HearMe.app
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" HearMe.app/Contents/Info.plist
codesign --verify --deep --strict --verbose=2 HearMe.app
spctl -a -vv HearMe.app
xcrun stapler validate HearMe.app
mkdir -p home out
CFFIXED_USER_HOME="$dir/home" HearMe.app/Contents/MacOS/HearMe --ui-test "$dir/out"
