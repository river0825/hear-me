#!/bin/bash
# Round 4, second batch. $1: lines | verify | old. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~')] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1 | grep -v '^\[hearme\]' | tr '\n' '~' | sed 's/ /./g'; echo; }
run() { echo "[$2] $(.build/debug/HearMe --polish-text "$1" --tone "$2" --one-line 2>&1 | grep -v '^\[hearme\]' | tail -n +3 | tr '\n' ' ')"; }
p() { echo "=== $1"; run "$1" aiPrompt; run "$1" aiPrompt; run "$1" general; }
case "$1" in
lines)
# Line ends print as ~ and spaces as dots. The command adds one ~ of its own at the end.
q "明天的會議改到下午三點開始，請大家先看附件。
" "改短一點"
q "    total = price * count
    return total
" "把 total 改名叫 amount"
q "
npm run lint

" "改成跑測試"
;;
verify)
# The last request is always how to check the work.
p "留言的時間現在都顯示成美國時間改成照使用者的時區顯示資料庫裡存的不要動最後把電腦的時區換成日本看時間對不對"
p "上傳大檔案會卡在一半幫我改成分段上傳檔案大小的上限維持兩百 MB 改完用很慢的網路傳一個影片看會不會斷掉"
p "通知的聲音太大聲了改成跟系統的音量一樣不要改通知的內容然後模擬連續來五則通知看會不會疊在一起"
p "購物車重新整理以後會變成空的幫我存在瀏覽器裡面不要存價格因為價格會變最後開兩個分頁看數量有沒有一樣"
;;
old)
p "把登入的錯誤次數記到資料庫裡超過五次就寄信給管理員信的內容不要放密碼也不要放完整的信箱寄信失敗的話不能影響登入然後寫測試把寄信的部分換成假的"
p "資料庫的備份昨天失敗了硬碟滿了舊的備份只留七天其他的刪掉但是每個月一號的那份不能刪刪之前先列出來給我看我說可以你再動手最後把剩下的空間告訴我"
;;
esac
