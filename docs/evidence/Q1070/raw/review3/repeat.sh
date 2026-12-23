#!/bin/bash
# Round 3: same dictation three times in both tones, to see what is stable. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
p() { echo "=== $1"
 for t in aiPrompt aiPrompt aiPrompt general general general; do echo "[$t] $(.build/debug/HearMe --polish-text "$1" --tone $t --one-line 2>&1 | tail -n +4 | tr '\n' ' ')"; done; }
p "資料庫的備份昨天失敗了硬碟滿了舊的備份只留七天其他的刪掉但是每個月一號的那份不能刪刪之前先列出來給我看我說可以你再動手最後把剩下的空間告訴我"
p "把 README 的安裝步驟重寫現在太長了新人看不懂指令要可以直接複製環境變數的說明不要刪最後照著步驟從頭裝一次確認跑得起來"
p "昨天部署之後首頁的載入時間從一秒變成四秒我懷疑是那個新的統計圖表套件太大先幫我看打包出來每個檔案多大如果真的是它就改成滑到那一區才載入其他頁面先不要動"
p "測試環境的帳號太多了幫我列出三個月沒登入的先不要刪等我看過名單我說好你才刪管理員的帳號一律留著刪完把數量告訴我"
p "這個分支先不要合併等小組看過他們說沒問題你再合併合併之前把版本號加一然後跑一次完整的測試有失敗就停下來跟我說"
