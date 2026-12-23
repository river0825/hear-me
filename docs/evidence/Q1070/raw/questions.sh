#!/bin/bash
# Speech about a selection. $1: ask1 | ask2 (must open the answer window) | edit (must be an edit, except where code would be replaced by prose). One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
C='const total = items.reduce((a, b) => a + b.price, 0)'
F='const user = await db.users.findOne({ id }); return user.name'
T='我們下週會推出新版本，登入會變快，也修掉幾個閃退的問題，請大家記得更新。'
q() { echo "=== [${1:0:30}] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1; }
case "$1" in
ask1) for s in "改成 for 迴圈效能差多少" "把這個變數的用途講給我聽" "說一下改成 for 迴圈的影響" "換個說法解釋一下" "寫這段的人是想算總價吧" "換成 map 會比較快吧" "改成這樣應該沒問題吧"; do q "$C" "$s"; done
      for s in "幫我確認這段加上快取以後安不安全" "修這個要多久" "tell me if this change is safe" "加上 try catch 就不會壞了吧" "刪掉這行沒關係吧"; do q "$F" "$s"; done ;;
ask2) for s in "刪掉這行可以嗎" "加上索引查詢會變快" "聽說改成 map 更快" "移除這個套件的風險" "這樣寫會不會記憶體爆掉" "改成 for 迴圈效能差很多" "寫個註解都看不出來這在幹嘛"; do q "$F" "$s"; done ;;
edit) for s in "改短一點" "濃縮成一句話" "把為什麼要更新那句拿掉" "翻成英文" "語氣正式一點" "幫我把這段改成條列"; do q "$T" "$s"; done
      for s in "把 total 改名叫 sum" "加上註解" "改成 for 迴圈"; do q "$C" "$s"; done
      q "$F" "加上 try catch" ;;
esac
