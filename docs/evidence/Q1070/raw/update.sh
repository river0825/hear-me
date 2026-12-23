#!/bin/bash
set -e
cd "$1"
gh release download v0.3.0 -R river0825/hear-me -p HearMe.zip --clobber
ditto -x -k HearMe.zip .
echo "before: $(plutil -extract CFBundleShortVersionString raw HearMe.app/Contents/Info.plist)"
./HearMe.app/Contents/MacOS/HearMe --check-update
./HearMe.app/Contents/MacOS/HearMe --update --target "$1/HearMe.app"
echo "after: $(plutil -extract CFBundleShortVersionString raw HearMe.app/Contents/Info.plist)"
spctl -a -vv HearMe.app
codesign --verify --deep --strict HearMe.app && echo "signature ok"
./HearMe.app/Contents/MacOS/HearMe --check-update
