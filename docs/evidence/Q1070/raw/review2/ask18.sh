#!/bin/bash
# Review round 2: the 18 phrasings listed in ux-review-1.md
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/review2
B=.build/debug/HearMe
C='const total = items.reduce((a, b) => a + b.price, 0)'
A='def avg(xs): return sum(xs) / len(xs)'
E='TypeError: Cannot read properties of undefined (reading "map")'
q() { echo "=== [$1] <- $2"; "$B" --command "$1" --say "$2" 2>&1; }
q "$E" "這個錯誤是什麼意思"
q "$E" "我下一步要做什麼"
q "zsh: command not found: pnpm" "這要怎麼解決"
q "Segmentation fault: 11" "為什麼會這樣"
q "$C" "這段在做什麼用的"
q "$C" "這樣寫對嗎"
q "$C" "有更好的寫法嗎"
q "Segmentation fault: 11" "這很嚴重嗎"
q "npm ERR! code ERESOLVE" "教我怎麼修"
q "$C" "這行有沒有 bug"
q "$A" "這段會不會有問題"
q "$C" "空陣列的時候會不會壞掉"
q "$A" "xs 是空的會不會壞"
q "$A" "這段在幹嘛"
q "$C" "這是哪種寫法"
q "$C" "看不懂"
q "$C" "跟用 for 迴圈差在哪"
q "Segmentation fault: 11" "是我的問題還是套件的問題"
