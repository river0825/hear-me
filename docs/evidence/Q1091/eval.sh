#!/bin/bash
# Q1091 eval: Chinese speech, general tone, output English. Each case runs N times (default 12).
# Prints one line per run: case<TAB>han-count<TAB>output. Summary at the end.
# Usage: HOME_DIR=<throwaway home> [N=12] docs/evidence/Q1091/eval.sh [binary]
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
B="${1:-.build/debug/HearMe}"
N="${N:-12}"
CASES=(
  "欸 那個 我想說 我們 我們是不是應該先把 首頁改好 再 再來弄付款 因為 嗯 使用者第一眼看到的是首頁嘛"
  "那個 我們的 release notes 要先寫好 然後 再 再把 GitHub 上的 issue 關掉"
  "欸 這個 bug 我覺得是 登入頁的 API 太慢 我們要不要先加個快取"
  "我下禮拜三要請假 所以 那個 週會可以改到週四嗎"
  "嗯 把這個按鈕改成藍色 然後字大一點 因為長輩看不清楚"
  "這次發版要做三件事 第一更新登入頁 第二修掉那個閃退的問題 第三寫 release notes"
  "你可以幫我把這份報告寄給老闆嗎 順便 cc 給小王"
  "我們是不是先把 首頁 弄好 再來 處理 付款 的部分"
)
declare -a HITS
for i in "${!CASES[@]}"; do HITS[$i]=0; done
total=0
for i in "${!CASES[@]}"; do
  for r in $(seq 1 "$N"); do
    out=$("$B" --polish-text "${CASES[$i]}" --lang english --tone general 2>/dev/null | sed -n '/^polished/,$p' | tail -n +2)
    flat=$(printf '%s' "$out" | tr '\n' ' ')
    han=$(printf '%s' "$out" | perl -CS -ne '$n += () = /\p{Han}/g; END { print $n+0 }')
    if [ "$han" -gt 0 ]; then HITS[$i]=$((HITS[$i] + 1)); total=$((total + 1)); fi
    printf 'c%d\t%s\t%s\n' "$((i + 1))" "$han" "$flat"
  done
done
echo "== summary (runs with any Chinese character, out of $N each)"
for i in "${!CASES[@]}"; do echo "c$((i + 1)): ${HITS[$i]}/$N"; done
echo "total: $total/$(( ${#CASES[@]} * N ))"
