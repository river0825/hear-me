#!/bin/bash
# Round 3: which selections are kept, which are replaced. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | cut -c1-90)] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1; }
q 'git status' "改成簡短格式"
q 'npm run build' "改成跑測試"
q 'brew install pnpm' "改成裝 yarn"
q 'npm install && npm test' "改成只跑測試"
q 'python3 manage.py migrate' "改成先看會跑哪些"
q 'kubectl get pods' "加上看全部的命名空間"
q 'FROM node:22
WORKDIR /app
COPY . .
RUN npm ci' "換成 node 24"
q '- name: 安裝套件
  run: npm ci
- name: 跑測試
  run: npm test' "把安裝套件改成安裝相依套件"
q '{
  "title": "首頁",
  "menu": "選單"
}' "把首頁改成主頁"
q 'def greet
  puts "hello"
end' "改成印 bye"
q '# 計算總價
# 只算有效的項目
total = sum(i.price for i in items if i.active)' "把註解翻成英文"
q '.card {
  color: red;
}' "改成藍色"
q 'user logged in from new device' "改成大寫開頭"
q '<h1>歡迎回來</h1>
<p>請先登入再繼續</p>' "把標題改成你好"
q '| 指令 | 用途 |
| npm ci | 安裝 |' "把安裝改成安裝套件"
