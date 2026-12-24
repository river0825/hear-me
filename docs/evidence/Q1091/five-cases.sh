#!/bin/bash
# The five standing cases plus two edits. HOME_DIR: throwaway home. AUDIO: folder of make-test-audio.sh clips.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
B="${1:-.build/debug/HearMe}"
echo "== correction"; $B --transcribe "$AUDIO/zh-correction.wav" --polish --tone general 2>&1
echo "== list"; $B --transcribe "$AUDIO/zh-list.wav" --polish --tone casual --dict "release notes" 2>&1
echo "== dictionary"; $B --transcribe "$AUDIO/zh-dict.wav" --polish --tone formal --dict "IronNote,拆招,匯出" 2>&1
echo "== english stays english"; $B --transcribe "$AUDIO/en-filler.wav" --locale en_US --polish --tone formal 2>&1
echo "== translate"; $B --polish-text "欸 那個 我想說 我們 我們是不是應該先把 首頁改好 再 再來弄付款 因為 嗯 使用者第一眼看到的是首頁嘛" --lang english 2>&1
T="我們這次的更新把登入流程重做了，速度快很多，也修了幾個閃退。"
echo "== edit: translate"; $B --command "$T" --say "嗯 幫我翻成英文 然後語氣正式一點" 2>&1
echo "== edit: shorten"; $B --command "$T" --say "幫我縮短成一句" 2>&1
