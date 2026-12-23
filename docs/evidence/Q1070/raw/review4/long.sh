#!/bin/bash
# Round 4, reviewer's own long dictations: AI prompt three times, the ordinary tone twice. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
run() { echo "[$2] $(.build/debug/HearMe --polish-text "$1" --tone "$2" --one-line 2>&1 | grep -v '^\[hearme\]' | tail -n +3 | tr '\n' ' ')"; }
p() { echo "=== $1"; run "$1" aiPrompt; run "$1" aiPrompt; run "$1" aiPrompt; run "$1" general; run "$1" general; }
p "相簿頁往下滑的時候圖片會閃一下應該是每次都重新載入幫我把看過的圖片留在記憶體最多留一百張超過就丟掉最舊的縮圖的尺寸不要改最後用舊手機滑到底看會不會當掉"
p "匯出報表現在要等很久使用者以為壞掉了先加一個進度條再看看查詢能不能快一點資料表的結構不可以動欄位名稱也維持原樣做完拿一萬筆的資料測一次把時間寫給我"
p "會員改了信箱之後舊的信箱還是收得到通知這樣不對你先找出寄信的地方有幾個列出來等我確認再改不要直接刪掉舊的資料因為客服還要查改完寄一封給新的信箱試試看"
p "預約的時段現在可以重複訂同一個人訂兩次也不會擋我要的是同一個時段只能有一個人如果有人正在付款就先保留十分鐘管理員可以不受這個限制付款的流程先不要碰然後模擬兩個人同時按看結果對不對"
p "深色模式的時候圖表的線看不清楚把顏色換成亮一點的淺色模式維持現在的樣子圖例的文字也要一起調整不要用紅色跟綠色分好壞因為有人分不出來改完兩種模式各截一張圖給我"
p "the export button does nothing on safari I think the popup is blocked please open the file in the same tab instead don't change the file name and keep the csv format then test it on safari and chrome"
p "把首頁的輪播拿掉改成一張固定的圖圖片我等一下給你先用灰色的方塊代替按鈕的文字跟連結都留著手機版的高度不要超過半個螢幕其他頁面有用到輪播的不要動改完看一下首頁載入變快多少"
