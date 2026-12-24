#!/bin/zsh
# usage: matrix.sh <HearMe binary> <audio dir> <lang> <tone> <clip...>   one run per clip, as the app does it (two languages)
bin=$1; dir=$2; lang=$3; tone=$4; shift 4
for c in "$@"; do
  echo "## $c lang=$lang tone=$tone"
  "$bin" --transcribe "$dir/$c.wav" --locale zh_TW --locale2 en_US --polish --lang $lang --tone $tone 2>&1 | grep -v confidence
done
