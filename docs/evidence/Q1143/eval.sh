#!/bin/zsh
# Each clip N times (default 12) the way the app does it: audio -> recognizer (two languages) -> polish + translate.
# usage: eval.sh <HearMe binary> <audio dir> <english|traditionalChinese> <clip...>; prints clip, run, output.
bin=$1; dir=$2; lang=$3; shift 3
for c in "$@"; do
  for i in $(seq 1 ${N:-12}); do
    out=$("$bin" --transcribe "$dir/$c.wav" --locale zh_TW --locale2 en_US --polish --lang $lang 2>/dev/null | sed -n '/^polished/,$p' | tail -n +2 | tr '\n' ' ')
    printf '%s\t%s\t%s\n' "$c" "$i" "$out"
  done
done
