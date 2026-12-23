#!/bin/bash
# Round 4, reviewer's own selections. $1: ask | edit | code | space. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~')] <- $2 ${3:+(app $3)}"; .build/debug/HearMe --command "$1" --say "$2" ${3:+--app "$3"} 2>&1; }
N='社區游泳池下週二開始換水，預計三天，換水期間淋浴間照常開放。'
E='Thanks for coming to the workshop on Saturday. We will send the slides next week.'
L='各位住戶大家好，因為最近垃圾分類的狀況不太理想，所以管委會想要跟大家提醒一下，紙類跟塑膠請務必要分開來放，謝謝大家的配合。'
PY='def area(w, h):
    if w < 0:
        return None
    return w * h'
JS='for (let i = 0; i <= list.length; i++) { show(list[i].name) }'
case "$1" in
ask)
q "$JS" "這樣寫會不會超出範圍"
q "$PY" "為什麼要檢查小於零"
q "zsh: permission denied: ./deploy.sh" "這個要怎麼處理" com.apple.Terminal
q "$N" "淋浴間可以用嗎"
q "$N" "幾號開始"
q "$N" "負責換水的人是誰"
q "$E" "投影片什麼時候會寄"
q "tar -xzf backup.tgz -C /srv" "這行在做什麼" com.apple.Terminal
;;
edit)
q "$L" "改短一點"
q "$L" "改成條列"
q "$N" "把三天改成五天"
q "$N" "翻成英文"
q "$E" "改正式一點"
q "$E" "把 Saturday 改成 Sunday"
q "$N" "語氣親切一點"
q "明天下午兩點開會。" "改短一點"
q "$N" "改成跟原本一樣"
;;
code)
q "$PY" "把 area 改名叫 size" com.microsoft.VSCode
q "$PY" "加上型別註記"
q "$JS" "修掉超出範圍的錯誤"
q "chmod 644 deploy.sh" "改成可以執行"
q "chmod 644 deploy.sh" "改成可以執行" com.apple.Terminal
q 'retries: 3
timeout: 30' "把 timeout 改成 60"
q "SELECT * FROM orders WHERE paid = 0" "改成只抓前十筆"
;;
space)
# Is the line end, or the indentation, of the selection still there in what goes over it?
q "npm run lint
" "改成跑測試" com.google.Chrome
q "    return w * h" "改成回傳兩倍" com.google.Chrome
q "第一段寫的是今天的天氣很好我們去公園。
" "加上標點" com.google.Chrome
;;
esac
