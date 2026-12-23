B=.build/debug/HearMe
r() { o=$($B --polish-text "$2" --tone aiPrompt "${@:3}" | sed "1,2d;/^after rules/,+1d"); echo "=== $1
$o"; }
S="登入頁的 LoginForm 送出以後畫面會卡住我想要送出的時候按鈕先停用失敗的時候要顯示錯誤訊息不要動到後端的 API 改完跑一下測試"
L="那個我現在在做訂單的 dashball，目前圖表是每次打開頁面都重新抓資料，所以很慢我想要加一個 cache 五分鐘內不要重複抓呃不對改成十分鐘好了還有 orderService 點 ts 裡面的 fetchOrders 函式不要改名字因為別的地方也在用不要加新的套件最後要確認切換日期的時候圖表還是會更新，然後跑一下 npm run build"
r short "幫我把登入頁的標題改成歡迎回來"
r question "幫我看一下為什麼 CI 一直失敗是不是 node 版本的問題先不要改程式碼"
r medium "$S"
r long "$L" --one-line
r medium-en "$S" --lang english
r long-en "$L" --lang english --one-line
r cmd "git status" --lang english
r en "um the login button does nothing when I click it I want to show a spinner first don't touch config.json because the tests use it and then run npm test" --locale en_US
wait
