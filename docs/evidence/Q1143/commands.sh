#!/bin/zsh
# usage: commands.sh <HearMe binary>   selected text + spoken translation request
bin=$1
t() { echo "## [$2] $1"; "$bin" --command "$1" --say "$2" 2>&1; }
t "I think we should fix the settings page first and then deal with notifications." "翻譯"
t "I think we should fix the settings page first and then deal with notifications." "翻成中文"
t "I think we should fix the settings page first and then deal with notifications." "幫我翻譯這段"
t "I think we should fix the settings page first and then deal with notifications." "這段翻譯成中文"
t "The meeting has been moved to Friday because the client is travelling." "幫我把這段翻譯成中文"
t "The meeting has been moved to Friday because the client is travelling." "中文"
t "我覺得我們應該先把設定頁改好，再來處理通知。" "翻譯"
t "我覺得我們應該先把設定頁改好，再來處理通知。" "翻成英文"
t "我覺得我們應該先把設定頁改好，再來處理通知。" "幫我翻譯成英文"
t "會議改到星期五，因為客戶在出差。" "翻譯成英文"
t "會議改到星期五，因為客戶在出差。" "translate to English"
t "會議改到星期五，因為客戶在出差。" "英文"
t "會議改到星期五，因為客戶在出差。" "翻成日文"
