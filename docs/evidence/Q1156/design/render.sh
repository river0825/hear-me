#!/bin/bash
# Renders mock.html to PNG with a local headless Chromium. Usage: render.sh <path to chrome-headless-shell>
# Also writes sizes.txt: the size of every card as laid out in the mock.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
chrome="$1"
shot() {
  "$chrome" --headless --hide-scrollbars --allow-file-access-from-files --force-device-scale-factor=2 \
    --window-size="$2" --screenshot="$here/$1.png" "file://$here/mock.html#$1" 2>/dev/null
}
sizes() {
  "$chrome" --headless --allow-file-access-from-files --window-size=1580,1700 --dump-dom "file://$here/mock.html#$1" 2>/dev/null \
    | awk '/id="sizes"/{on=1;next} on&&/<\/script>/{exit} on'
}
shot notch-dark 1580,1590
shot flat-dark 1580,1590
shot flat-light 1580,1590
shot more-notch-dark 1580,2020
shot more-flat-light 1580,2020
{ echo "# flat"; sizes flat-light; sizes more-flat-light; echo "# notch"; sizes notch-dark; sizes more-notch-dark; } > "$here/sizes.txt"
