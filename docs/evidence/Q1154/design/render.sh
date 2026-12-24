#!/bin/bash
# Renders mock.html to PNG (2x) with a local headless Chromium. Usage: render.sh <path to chrome-headless-shell>
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
shot() {
  "$chrome" --headless --hide-scrollbars --allow-file-access-from-files --force-device-scale-factor=2 \
    --window-size="$2" --screenshot="$here/$1.png" "file://$here/mock.html#$1" 2>/dev/null
}
chrome="$1"
shot notch-dark 1580,1130
shot notch-light 1580,1130
shot flat-dark 1580,1130
shot flat-light 1580,1130
shot more 1580,1650
shot context 1580,1110
shot avoid 1580,1110
shot geometry 1580,700
