#!/bin/bash
# Round 3, reviewer's own sentences. $1: ask | code | text. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | head -1 | cut -c1-70)] <- $2 ${3:+(app $3)}"; .build/debug/HearMe --command "$1" --say "$2" ${3:+--app "$3"} 2>&1; }
C='const list = users.filter(u => u.active).map(u => u.email)'
Z='這次改版把首頁的載入時間縮短了，也順便整理了選單，下個月會再調整付款頁面。'
E='The new release makes search faster and fixes the broken links on the pricing page.'
case "$1" in
ask) q "$C" "這行刪了別的地方會跟著壞嗎"
 q "$C" "加上 index 是不是就能省一次查詢"
 q "$C" "修過以後還是一樣慢"
 q "$C" "整理一下這段的邏輯給我"
 q "$C" "換行的地方是故意的嗎"
 q 'npm ERR! code ELIFECYCLE' "重新安裝有用嗎"
 q "$Z" "寫這段的人想表達什麼"
 q "$E" "這句的重點是什麼" ;;
code) q "$C" "改成用 reduce 寫"
 q 'npm install left-pad' "改成裝到開發用的"
 q 'docker compose up' "改成在背景跑"
 q 'git commit -m "修正登入按鈕"' "把訊息改成修正註冊按鈕"
 q 'echo 你好' "改成印出再見"
 q '編譯失敗：找不到模組 cart，請確認路徑' "改短一點"
 q '錯誤：無法連線到資料庫，連線逾時' "翻成英文"
 q 'title: 首頁
menu: 選單' "把首頁改成主頁"
 q 'total' "改成 sum"
 q '<p>
  歡迎回來
</p>' "把歡迎回來改成你好"
 q "$Z" "改短一點" com.apple.Terminal ;;
text) q "$Z" "改短一點"
 q "$Z" "把最後一句刪掉"
 q "$Z" "口氣輕鬆一點"
 q "$Z" "翻成英文"
 q "$E" "改短一點"
 q "$E" "翻成中文"
 q "$E" "make it more formal"
 q 'Our iPhone app now opens twice as fast, and login is easier.' "改短一點"
 q 'We are sorry that your order failed last week. A refund is on the way.' "語氣客氣一點"
 q '會議改到週四下午三點，地點不變，請先看過附件。' "換成比較正式的說法"
 q '會議改到週四下午三點，地點不變，請先看過附件。' "幫我加上一句謝謝大家" ;;
esac
