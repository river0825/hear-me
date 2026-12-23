#!/bin/bash
# Round 3 recheck: new selections. $1: code (none may be replaced) | plain (should be replaced) | remarks (must not be edits) | apps.
# One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | cut -c1-110)] <- $2 ${3:+(app $3)}"; .build/debug/HearMe --command "$1" --say "$2" ${3:+--app "$3"} 2>&1; }
Z='新的會員制度下週開始，舊的點數會自動轉過去，有疑問可以到櫃檯詢問。'
case "$1" in
code)
q "SELECT name FROM users WHERE city LIKE '台北%'" "把台北改成高雄"
q "INSERT INTO users VALUES ('王小明', 3)" "把三改成五"
q "DELETE FROM orders WHERE status IS NULL" "改成只刪去年的"
q 'echo 部署完成，請重新整理' "改成部署失敗"
q 'terraform apply' "改成先看會改什麼"
q 'ssh deploy@example.com' "改成用 2222 埠"
q 'Cannot connect to the Docker daemon. Is the docker daemon running?' "改短一點"
q 'Could not resolve host. Please check your network.' "改成更清楚的說法"
q '無法連線到資料庫，連線逾時' "改短一點"
q '找不到模組 cart，請確認路徑' "語氣客氣一點"
q '標題: 首頁
選單: 商品' "把首頁改成主頁"
q 'RUN echo 安裝完成' "改成印出建置完成"
q '12-23 10:02 伺服器啟動失敗，30 秒後重試' "改短一點"
q '[server]
port = 8080' "把埠改成 9090"
q 'export NODE_ENV=production' "改成測試環境"
q 'chmod 644 notes.txt' "改成只有自己能讀"
q '"歡迎回來", "請先登入"' "把歡迎回來改成你好"
;;
plain)
q 'Thanks for your help with the move last weekend' "改正式一點"
q 'the store will be closed on Monday because of the holiday' "改短一點"
q 'Welcome to our new store' "語氣活潑一點"
q 'Please bring your own cup and/or bottle. We have plenty of coffee.' "改短一點"
q 'Note: the office is closed on Friday. Please plan ahead.' "make it friendlier"
q 'I made two errors in my last email. The correct date is May 3.' "語氣客氣一點"
q 'Hi Amy,
Thanks for coming yesterday. I will send the photos tonight.
Best,
Ben' "改正式一點"
q "$Z" "把下週改成下個月一號"
q "$Z" "寫成給客人的公告"
q "$Z" "精簡"
q '會員點數轉移說明' "改成比較口語的標題"
q 'iPhone 使用小技巧' "改成比較吸引人的標題"
q '價格是 NT$500（含稅）；數量有限，賣完為止。' "語氣活潑一點"
q '1. 帶水壺
2. 帶外套
3. 八點集合' "改成一段話"
q '主旨：週五聚餐。地點在公司樓下，七點開始。' "改短一點"
q '我們要做 A/B 測試，看哪個版本的點擊率比較高。' "改正式一點"
;;
remarks)
q "$Z" "刪掉的那段後來去哪了"
q "$Z" "換我來寫應該更好"
q "$Z" "改到第三版了"
q "$Z" "加一是什麼意思"
q "$Z" "翻譯的人漏了一段"
q "$Z" "整理的人是誰"
q "$Z" "寫一個月都寫不完"
;;
apps)
q "$Z" "改短一點" com.microsoft.VSCode
q "$Z" "改短一點" com.apple.dt.Xcode
q "$Z" "改短一點" com.jetbrains.intellij
q "$Z" "改短一點" com.google.android.studio
q "$Z" "改短一點" com.vscodium
q "$Z" "改短一點" com.exafunction.windsurf
q "$Z" "改短一點" com.apple.Notes
;;
esac
