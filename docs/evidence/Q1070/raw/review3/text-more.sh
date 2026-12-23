#!/bin/bash
# Round 3: plain Chinese text. First group must replace, second group must not. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | cut -c1-60)] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1; }
Z='這次改版把首頁的載入時間縮短了，也順便整理了選單，下個月會再調整付款頁面。'
echo "##### must replace"
q "$Z" "把下個月改成一月"
q "$Z" "最後加一句如果有問題請找客服"
q "$Z" "加上一句如果有問題請找客服"
q "$Z" "語氣活潑一點"
q "$Z" "寫得更有禮貌"
q "$Z" "分成三點"
q "客服什麼時候會回覆還不確定，請大家先等一下。" "把什麼時候改成何時"
q "$Z" "拿掉付款頁面那段"
echo "##### must not replace"
q "$Z" "改成條列別人比較看得懂嗎"
q "$Z" "翻得不太順"
q "$Z" "整理得很亂"
q "$Z" "改版的事情之前有說過了"
q "$Z" "修好了沒"
