#!/bin/bash
# Round 3: questions and remarks about a command, error or YAML. None may replace it. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | cut -c1-60)] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1; }
q 'npm run build' "修好了沒"
q 'docker compose up' "改過好幾次都沒用"
q 'docker compose up' "換一台電腦跑就壞掉"
q '編譯失敗：找不到模組 cart，請確認路徑' "修了三次還是一樣"
q '- name: 安裝套件
  run: npm ci' "刪掉快取再跑也一樣"
q 'npm install left-pad' "改成裝到開發用的"
q 'docker compose up' "改成在背景跑"
q 'const list = users.filter(u => u.active)' "修了三次還是一樣"
