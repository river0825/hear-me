#!/bin/bash
# Review round 2: the reviewer's own questions (should be answer) and change requests (should be edit)
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/review2
B=.build/debug/HearMe
C='const total = items.reduce((a, b) => a + b.price, 0)'
F='const user = await db.users.findOne({ id }); return user.name'
T='我們下週會推出新版本，登入會變快，也修掉幾個閃退的問題，請大家記得更新。'
q() { echo "=== [$1] <- $2"; "$B" --command "$1" --say "$2" 2>&1; }
if [ "$1" = q ]; then
echo "##### questions, expected: answer"
q "$F" "user 如果是 null 會發生什麼事"
q "$F" "刪掉這行沒關係吧"
q "$F" "這裡少了 await 對吧"
q "$C" "改成 for 迴圈效能差多少"
q "$C" "換成 map 會比較快吧"
q "$C" "告訴我這行的用途"
q "$C" "把這個變數的用途講給我聽"
q "$F" "加上 try catch 就不會壞了吧"
q "$F" "is this safe to remove"
q "$F" "tell me if this change is safe"
else
echo "##### change requests, expected: edit"
q "$T" "改短一點"
q "$T" "可以幫我改得更客氣嗎"
q "$T" "翻成英文"
q "$C" "把 total 改名叫 sum"
q "$T" "把最後一句刪掉"
q "$T" "語氣正式一點"
fi
