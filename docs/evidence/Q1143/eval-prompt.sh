#!/bin/zsh
# AI prompt tone with English output, N times (default 12). usage: eval-prompt.sh <HearMe binary>
for i in $(seq 1 ${N:-12}); do
  "$1" --polish-text "幫我看一下為什麼 CI 一直失敗是不是 node 版本的問題先不要改程式碼" --tone aiPrompt --lang english 2>/dev/null | sed -n '/^prompt/,$p' | sed 's/, [0-9.]*s//' | tr '\n' ' '; echo
done
