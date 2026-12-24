#!/bin/zsh
# Selected text + spoken translation, N times each (default 12). usage: eval-commands.sh <HearMe binary> <en|zh>
bin=$1
t() { for i in $(seq 1 ${N:-12}); do printf '%s\t%s\n' "$2" "$("$bin" --command "$1" --say "$2" 2>&1 | grep -vE '^(intent|original kept|result)' | tr '\n' ' ')"; done; }
if [ "$2" = zh ]; then
  for say in 翻譯 翻成英文; do t "我覺得我們應該先把設定頁改好，再來處理通知。" $say; done
  t "會議改到星期五，因為客戶在出差。" 幫我翻譯這段
else
  for say in 翻譯 翻成中文; do t "I think we should fix the settings page first and then deal with notifications." $say; done
  t "The meeting has been moved to Friday because the client is travelling." 幫我翻譯這段
fi
