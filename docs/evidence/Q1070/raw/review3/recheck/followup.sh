#!/bin/bash
# Round 3 recheck, second batch: what the first batch turned up. $1: who | han | cut. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | cut -c1-110)] <- $2 ${3:+(app $3)}"; .build/debug/HearMe --command "$1" --say "$2" ${3:+--app "$3"} 2>&1; }
p() { echo "=== $1"
 for t in aiPrompt aiPrompt aiPrompt general general; do echo "[$t] $(.build/debug/HearMe --polish-text "$1" --tone $t --one-line 2>&1 | grep -v '^\[hearme\]' | tail -n +4 | tr '\n' ' ')"; done; }
Z='新的會員制度下週開始，舊的點數會自動轉過去，有疑問可以到櫃檯詢問。'
M='Hi team, the meeting moved to Thursday at three. The room is the same.'
case "$1" in
who)
q "$Z" "整理的人是誰"
q "$Z" "修改的人是誰"
q "$Z" "寫這段的是誰"
q "$Z" "翻譯要找誰"
q "$Z" "修這段要幾天"
q "$Z" "刪掉第二句意思就不一樣了"
q "$M" "翻譯這封信的人是誰"
;;
han)
q "SELECT name FROM users WHERE city LIKE '台北%'" "把台北改成高雄" com.google.Chrome
q "SELECT name FROM users WHERE city LIKE '台北%'" "把台北改成高雄" com.microsoft.VSCode
q "SELECT name FROM users WHERE city LIKE '台北%'" "把台北改成高雄" com.exafunction.windsurf
q 'RUN echo 安裝完成' "改成印出建置完成" com.google.android.studio
q '"歡迎回來", "請先登入"' "把歡迎回來改成你好" com.google.android.studio
q 'COPY 說明文件 /app' "改成複製到 docs"
q 'UPDATE shops SET city TO 台南' "把台南改成高雄"
;;
cut)
p "把登入的錯誤次數記到資料庫裡超過五次就寄信給管理員信的內容不要放密碼也不要放完整的信箱寄信失敗的話不能影響登入然後寫測試把寄信的部分換成假的"
p "活動頁的倒數計時在換日的時候會多一天我猜是時區的問題先寫一個會失敗的測試再修修好之後不要順便整理別的程式碼測試過了把改了哪幾行告訴我我同意你再提交"
p "訂單取消之後庫存沒有加回去先查一下是哪裡漏掉了修好之後補測試取消一半的訂單也要算進去金額的欄位不要動然後寫一段說明給客服看"
p "把通知的開關做成每個人可以自己設定預設是開的舊的使用者照他們現在的設定不要全部重設然後寫文件說明怎麼新增一種通知"
;;
esac
