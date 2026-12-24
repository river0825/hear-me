#!/bin/bash
# Q1091: the second pass alone, on real mixed outputs (from Q1070 r5-translate-repeat.txt and made-up ones).
# Each draft runs N times (default 12). Prints case<TAB>han-count<TAB>output, then a summary.
# Usage: HOME_DIR=<throwaway home> [N=12] docs/evidence/Q1091/eval-repair.sh [binary]
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
B="${1:-.build/debug/HearMe}"
N="${N:-12}"
RAWS=(
  "欸 那個 我想說 我們 我們是不是應該先把 首頁改好 再 再來弄付款 因為 嗯 使用者第一眼看到的是首頁嘛"
  "那個 我們的 release notes 要先寫好 然後 再 再把 GitHub 上的 issue 關掉"
  "這次發版要做三件事 第一更新登入頁 第二修掉那個閃退的問題 第三寫 release notes"
  "我下禮拜三要請假 所以 那個 週會可以改到週四嗎"
)
DRAFTS=(
  "We should maybe先把 the homepage fixed, then work on the payment. Because the user sees the homepage first."
  "Our release notes need to be written first, then 再把 the issue on GitHub 關掉."
  $'This release has three things to do:\n1. Update the login page\n2. 修掉那個閃退的問題\n3. Write the release notes'
  "I need to 請假 next Wednesday, so can the 週會 be moved to Thursday?"
)
declare -a HITS
for i in "${!DRAFTS[@]}"; do HITS[$i]=0; done
total=0
for i in "${!DRAFTS[@]}"; do
  for r in $(seq 1 "$N"); do
    out=$("$B" --finish-english "${DRAFTS[$i]}" --raw "${RAWS[$i]}" 2>/dev/null)
    flat=$(printf '%s' "$out" | tr '\n' '|')
    han=$(printf '%s' "$out" | perl -CS -ne '$n += () = /\p{Han}/g; END { print $n+0 }')
    if [ "$han" -gt 0 ]; then HITS[$i]=$((HITS[$i] + 1)); total=$((total + 1)); fi
    printf 'd%d\t%s\t%s\n' "$((i + 1))" "$han" "$flat"
  done
done
echo "== summary (runs still with a Chinese character, out of $N each)"
for i in "${!DRAFTS[@]}"; do echo "d$((i + 1)): ${HITS[$i]}/$N"; done
echo "total: $total/$(( ${#DRAFTS[@]} * N ))"
