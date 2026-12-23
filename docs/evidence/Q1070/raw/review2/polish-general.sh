#!/bin/bash
# Review round 2: the "more" cases with the general tone, for comparison
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/review2
B=.build/debug/HearMe
g() { echo "=== $1"; "$B" --polish-text "$1" --tone general 2>&1 | tail -n +3; }
g "圖片上傳現在是一張一張傳很慢我想改成一次傳三張傳失敗的那張自動重試兩次畫面上的進度條不要拿掉改完傳二十張試試看"
g "報表的日期現在是用伺服器的時區我想把它改成使用者的時區資料庫裡存的還是 UTC 不要動匯出的檔案也要一起改最後跑一下 npm test"
g "登入失敗五次要鎖十五分鐘鎖住的時候畫面要寫還要等多久管理員可以手動解鎖不要用 email 通知先把後端做好前端我再跟你說"
g "幫我把訂單查詢的那支 API 加上分頁一頁五十筆前端已經在傳 page 這個參數了只是後端沒有理它回傳的格式不要變只能多加一個 total"
