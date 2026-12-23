#!/bin/bash
# Round 4 recheck, own cases. $1: edges | sections | more | long. One model call at a time. All sentences are made up.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | sed 's/ /./g')] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1 | grep -v '^\[hearme\]' | tr '\n' '~' | sed 's/ /./g'; echo; }
run() { echo "[$2] $(.build/debug/HearMe --polish-text "$1" --tone "$2" --one-line 2>&1 | grep -v '^\[hearme\]' | tail -n +3 | tr '\n' ' ')"; }
p() { echo "=== $1"; run "$1" aiPrompt; }
case "$1" in
edges)
# Spaces print as dots, line ends as ~. The command adds one ~ of its own at the end.
q "        if count > 10:
            print(count)
            stop()
" "把 10 改成 20"
q "停車場今天整天施工，請大家把車子停到後面的空地。


" "改短一點"
q "週五的倉庫盤點延到下週一早上十點，請各組組長提早十分鐘到場。
" "改得客氣一點"
q "    npm install lodash" "把 lodash 改成 dayjs"
q "  - 先關掉電源
  - 再拔掉插頭
" "第二項改成等十秒再拔插頭"
;;
sections)
p "結帳頁現在金額不對。幫我改成用折扣後的價錢算。不要動運費。"
p "改完價格以後，列表看起來就變慢了。幫我找出原因。資料表不要動。"
p "不知道是不是快取的關係，首頁變慢了。幫我把首頁的圖片壓縮。不要改版面。"
p "有沒有登入都會當掉。幫我修好設定頁。不要改登入的流程。"
p "幫我把排序改成照日期。不要動篩選。做完重新整理三次，看順序是不是一樣。"
p "幫我把匯入改成背景執行。檔案格式不要改。最後匯入一個空的檔案，看有沒有跳出錯誤訊息。"
;;
more)
p "最後一次看報表的時候金額不對。幫我找出原因。不要改報表的格式。"
p "改完登入頁以後，看訂單會不會跳回首頁要看運氣。幫我修好。不要動付款。"
q "  週一早上打掃教室。
  週二下午整理圖書。

" "每一行後面加上請準時"
;;
long)
p "相簿頁往下滑的時候圖片會閃一下應該是每次都重新載入幫我把看過的圖片留在記憶體最多留一百張超過就丟掉最舊的縮圖的尺寸不要改最後用舊手機滑到底看會不會當掉"
p "預約的時段現在可以重複訂同一個人訂兩次也不會擋我要的是同一個時段只能有一個人如果有人正在付款就先保留十分鐘管理員可以不受這個限制付款的流程先不要碰然後模擬兩個人同時按看結果對不對"
;;
esac
