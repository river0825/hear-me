#!/bin/bash
# usage: herdr.sh <binary> <isolated Herdr pid> <terminal shown in it>. Runs only against the core session q1070.
unset HC_TERMINAL_ID HC_TERMINAL_SOCKET HC_SCOPE
export HC_SESSION=q1070
timeout 10 hc keys "$3" ctrl+u
sleep 0.5
echo "1. a shell in Herdr has the keyboard; the AI prompt goes in as one line and is not sent"
"$1" --paste-to "$2" "目標：把標題改短。 | 限制：不要動 orderService.ts。 | 驗收：跑 npm test。"
sleep 1
timeout 10 hc read "$3" | tail -2
echo "2. the terminal has ended, nothing in Herdr takes text"
timeout 10 hc kill "$3" > /dev/null
sleep 2
"$1" --paste-to "$2" "沒有地方可貼"
echo "3. a process that never reads the clipboard"
sleep 30 &
P=$!
"$1" --paste-to "$P" "不會被收走的字"
kill "$P"
