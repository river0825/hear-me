#!/bin/bash
# Review round 2, second batch: how wide are the wrong calls
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/review2
B=.build/debug/HearMe
C='const total = items.reduce((a, b) => a + b.price, 0)'
F='const user = await db.users.findOne({ id }); return user.name'
T='我們下週會推出新版本，登入會變快，也修掉幾個閃退的問題，請大家記得更新。'
q() { echo "=== [$1] <- $2"; "$B" --command "$1" --say "$2" 2>&1; }
echo "##### questions, expected: answer"
q "$C" "改成這樣應該沒問題吧"
q "$F" "修這個要多久"
q "$C" "換個說法解釋一下"
q "$C" "寫這段的人是想算總價吧"
q "$C" "說一下改成 for 迴圈的影響"
q "$F" "幫我確認這段加上快取以後安不安全"
q "$F" "講解一下這段"
q "$F" "id 沒傳進來的話呢"
echo "##### change requests, expected: edit"
q "$T" "幫我把這段改成條列"
q "$T" "把為什麼要更新那句拿掉"
q "$T" "濃縮成一句話"
q "$T" "make it sound more friendly"
