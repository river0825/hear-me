#!/bin/bash
# Round 4, third batch: dictations with pauses, so the sections are what is tested. The last request says how to check.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
run() { echo "[$2] $(.build/debug/HearMe --polish-text "$1" --tone "$2" --one-line 2>&1 | grep -v '^\[hearme\]' | tail -n +3 | tr '\n' ' ')"; }
p() { echo "=== $1"; run "$1" aiPrompt; run "$1" aiPrompt; }
p "把購物車的總價改成含稅。不要動折扣的算法。最後拿三張舊訂單算一次，看金額對不對。"
p "幫我把日期的格式統一成年月日。資料庫裡的不要改。改完打開報表看日期對不對。"
p "幫我加一個批次上傳的按鈕。一次最多二十個檔案。最後上傳二十個大檔案看會不會當掉。"
p "把搜尋改成打完字才送出。不要改搜尋的介面。做完連續打十個字，看會不會變慢。"
p "幫我把登入改成記住帳號。密碼不能存。最後關掉瀏覽器再打開，看帳號有沒有留著。"
