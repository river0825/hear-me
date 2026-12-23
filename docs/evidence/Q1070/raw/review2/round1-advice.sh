#!/bin/bash
# Review round 2: the self-corrections and translations from round 1's suggestions
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/review2
B=.build/debug/HearMe
s() { t="$1"; shift; echo "=== $t $*"; "$B" --polish-text "$t" --tone aiPrompt --one-line "$@" 2>&1 | tail -n +3; }
s "把逾時改成三十秒不對改成二十秒"
s "先做登入頁說錯了先做註冊頁然後跑一下測試"
s "把 retry 次數改成三次不對五次好了然後逾時維持十秒不要動"
s "訂單列表在手機上會跑版我想要改成一欄不要動桌機的版面改完跑一下 npm run lint" --lang english
echo "=== edit with a reason"
"$B" --command "明天的會議改到三點，不要遲到。" --say "把語氣改得客氣一點然後說明原因" 2>&1
