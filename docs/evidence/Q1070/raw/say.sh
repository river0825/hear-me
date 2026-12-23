B=.build/debug/HearMe
export CFFIXED_USER_HOME=/private/tmp/claude-501/s/630795184336/scratchpad/th
s() { t="$1"; shift; echo "=== $t $*"; $B --polish-text "$t" "$@" 2>&1 | tail -n +3; }
SEARCH=呃那個我在想啊搜尋框打字的時候每按一個鍵就打一次\ API\ 這樣後端會被打爆所以我想說是不是等使用者停下來零點三秒再送然後那個舊的請求要取消掉不能讓舊的結果蓋掉新的最後開兩個分頁試一下確認不會互相影響
BANNER=首頁的輪播圖在\ iPad\ 上會被切掉一半我猜是高度寫死了你看一下\ banner\ 那個元件把高度改成跟著比例走手機版現在是好的不要弄壞然後圖片的檔名不要動改好之後用\ iPad\ 的寬度截一張圖給我看
MAIL=通知信寄出去之後標題會變成問號你先找原因再修資料庫的欄位不要改
ORD=第一把首頁的按鈕改成藍色第二把字放大第三把\ footer\ 的連結拿掉
VOICE=首頁的輪波圖在\ Ivant\ 上會被切掉一半我猜是高度寫死了把高度改成跟著比例走手機版不要弄壞改好之後結一。張圖給我看
P="--tone aiPrompt --one-line"
if [ "$1" = five ]; then
for t in "$SEARCH" "$BANNER" "$VOICE" "$ORD" "$MAIL"; do s "$t" $P; s "$t" --tone general; done
else
s 把\ retry\ 次數改成三次不對五次好了然後逾時維持十秒不要動 $P
s 把逾時改成三十秒不對改成二十秒 $P
s 把標題改成紅色不對藍色然後字放大一點不要改到按鈕 $P
s 先做登入頁說錯了先做註冊頁然後跑一下測試 $P
s 我跟客戶約禮拜五下午兩點不對三點開會記得提醒我帶合約 $P
s 列表現在顯示三筆不對應該是五筆 $P
s 通知信寄出去之後標題會變成問號我懷疑是編碼的問題你先找原因再修然後補一個測試確認中文標題寄得出去資料庫的欄位不要改 $P
s 訂單列表在手機上會跑版我想要改成一欄不要動桌機的版面改完跑一下\ npm\ run\ lint $P --lang english
s "$MAIL" $P --lang english
s "$SEARCH" $P --lang english
s git\ status $P
s 好繼續 $P
s 這個函式太長了幫我拆成小一點的但是行為要一模一樣 $P
fi
