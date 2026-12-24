#!/bin/zsh
# Test clips for Q1143. usage: make-audio.sh <dir>
set -eu
mkdir -p "$1"
zh() { say -v Meijia --data-format=LEI16@16000 -o "$1.wav" "$2"; }
en() { say -v Samantha --data-format=LEI16@16000 -o "$1.wav" "$2"; }
zh "$1/zh1" "明天下午三點我要跟客戶開會，請你幫我準備資料"
zh "$1/zh2" "這個功能什麼時候可以上線"
zh "$1/zh3" "我覺得我們應該先把設定頁改好，再來處理通知"
en "$1/en1" "I have a meeting with the client at three tomorrow afternoon, please prepare the documents"
en "$1/en2" "When can we ship this feature"
en "$1/en3" "I think we should fix the settings page first and then deal with notifications"
