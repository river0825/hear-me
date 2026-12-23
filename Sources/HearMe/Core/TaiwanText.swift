import Foundation

/// Deterministic repair of Apple's zh_TW recognizer output.
///
/// Root cause (Q1068): for the same audio the zh_TW model returns exactly the zh_CN transcript converted
/// character by character, and one-to-many characters always become the same — often wrong — variant:
/// 界面→界麵, 里面→裏麵, 表格→錶格, 系统→係統, 复制→復製, 注意→註意, 只要→隻要, 日历→日歷, 游标→遊標.
/// The information is lost at that point, so it is restored from the surrounding word. Only unambiguous
/// words are listed; anything that has a legitimate reading (牛肉麵, 手錶, 線上遊戲, 這隻有) is left alone.
enum TaiwanText {
    private struct Rule { let regex: NSRegularExpression; let template: String }

    /// Characters that make a following or preceding 麵 mean noodles / flour.
    private static let foodBefore = "碗份盤肉拉泡吃湯炒涼乾煮拌燴炸"
    private static let foodAfter = "粉條包食糊團糰店線攤館筋"

    private static func words(_ list: String) -> [(String, String)] {
        list.split(whereSeparator: \.isWhitespace).map { pair in
            let p = pair.split(separator: ">").map(String.init)
            return (p[0], p[1])
        }
    }

    /// Plain word → word. Safe as substrings.
    private static let plain: [(String, String)] = words("""
    裏>裡 墻>牆 癥狀>症狀 郵標>游標 遊標>游標 遊泳>游泳
    界麵>介面 麵對麵>面對面 錶格>表格 錶示>表示 代錶>代表 報錶>報表 錶單>表單 發錶>發表 錶現>表現 錶達>表達 錶情>表情 錶演>表演
    錶揚>表揚 圖錶>圖表 列錶>列表 外錶>外表 錶決>表決 錶明>表明 錶態>表態 錶述>表述 課錶>課表 時間錶>時間表 時刻錶>時刻表 行程錶>行程表
    儀錶>儀表 一覽錶>一覽表
    係統>系統 聯係>聯繫 體係>體系 係列>系列 科係>科系 學係>學系 星係>星系 語係>語系 派係>派系 係所>系所
    重覆>重複 重復>重複 復製>複製 復雜>複雜 答復>答覆 復習>複習 復數>複數
    製度>制度 限製>限制 體製>體制 強製>強制 抑製>抑制 製定>制定 製約>制約 編製>編制 管製>管制 節製>節制
    餅幹>餅乾 幹擾>干擾 若幹>若干 幹淨>乾淨 幹燥>乾燥 幹脆>乾脆 幹涉>干涉 幹預>干預
    行事歷>行事曆 農歷>農曆 週圍>周圍 佈料>布料
    註意>注意 關註>關注 註音>注音 專註>專注 註入>注入 註射>注射 註重>注重 投註>投注
    抽簽>抽籤 牙簽>牙籤
    沖突>衝突 沖刺>衝刺 沖動>衝動 沖擊>衝擊 緩沖>緩衝
    誌願>志願 意誌>意志 同誌>同志 鬥誌>鬥志 誌工>志工 誌氣>志氣 佔蔔>占卜
    迴來>回來 迴去>回去 迴家>回家 迴答>回答 迴應>回應
    闆麵>版面 麵闆>面板 模闆>模板 闆本>版本 主機闆>主機板 主機版>主機板 平闆>平板 看闆>看板 黑闆>黑板 白闆>白板 地闆>地板 木闆>木板 鋼闆>鋼板 天花闆>天花板 闆塊>板塊 表闆>表板
    特征>特徵 象征>象徵 征求>徵求 征才>徵才 征文>徵文 征稿>徵稿
    """)

    /// Words that need a look at their neighbours. (?<!…) / (?!…) list the legitimate readings.
    private static let contextual: [(String, String)] = [
        // 面: "上麵" is 上面 unless it runs into 麵包 / 麵粉…
        ("([上下裡外前後方頁畫當見全片平地書桌封版正負反背側層場局路海牆對水鏡店門臉顏表])麵(?![\(foodAfter)])", "$1面"),
        ("(?<![\(foodBefore)])麵(?=對|試|積|前|子|臨|談|具|孔|向|貌|額|膜|紙|交|議|授|罩|板)", "面"),
        // 制 / 製: 手機製造 must survive.
        ("控製(?![造作程])", "控制"),
        ("機製(?![造作程])", "機制"),
        // 髮: 開頭發現, 管理發布 must survive.
        ("(?<!開)頭發(?![現生送布佈出表起給展])", "頭髮"),
        ("理發(?=[師店廳院])", "理髮"),
        ("(?<=[去要])理發(?![現生送布佈出表起給展])", "理髮"),
        // 只 / 隻: after a number or demonstrative 隻 is a real measure word.
        ("(?<![一二兩三四五六七八九十百千萬幾這那每整半0-9 ])隻(?=[要有是能會好想剩需用看])", "只"),
        ("不隻(?=[是有要能會這那]|$|[，。、])", "不只"),
        // 曆: 今日歷史, 昨日歷經 must survive.
        ("日歷(?![史經年屆代任程來])", "日曆"),
        // 游: 線上遊戲, 地下遊客 must survive.
        ("([上中下])遊(?![戲客樂玩覽行園])", "$1游"),
        // 併: 整合並…, 結合並且 must survive.
        ("(?<![結配綜整組符聯融混])合並(?![且非不沒])", "合併"),
        ("並購", "併購"),
        ("皇後(?![面來])", "皇后"),
        // 籤: 目標簽到, 證書簽名 must survive.
        ("(?<!目)標簽(?![到署約名])", "標籤"),
        ("(?<!證)書簽(?![名署約到])", "書籤"),
        // 已: a homophone the model mishears; 可以貼上, 所以貼上, 用以貼上 must survive.
        ("(?<![可所得足難加予用給何])以貼上", "已貼上"),
        ("(?<![可所得足難加予用給何])以經(?![濟營理過驗典常費由])", "已經"),
        // Mainland wording, not a wrong variant: 台灣說網路. 上網絡繹不絕 must survive.
        ("網絡(?!繹)", "網路"),
    ]

    private static let rules: [Rule] = {
        var out = plain.map { Rule(regex: try! NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: $0.0)), template: $0.1) }
        out += contextual.map { Rule(regex: try! NSRegularExpression(pattern: $0.0), template: $0.1) }
        return out
    }()

    /// Only text the zh_TW recognizer produced needs this; other languages are returned untouched.
    static func repair(_ text: String, localeId: String) -> String {
        guard localeId.replacingOccurrences(of: "-", with: "_").hasPrefix("zh_TW") else { return text }
        return repair(text)
    }

    static func repair(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var s = text
        // 錶麵 is 錶面 (a watch dial) when the sentence is about watches, 表面 otherwise.
        let aboutWatches = ["手錶", "錶盤", "錶帶", "錶冠", "腕錶", "Watch", "watch", "Garmin"].contains { s.contains($0) }
        s = s.replacingOccurrences(of: "錶麵", with: aboutWatches ? "錶面" : "表面")
        for r in rules {
            s = r.regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: r.template)
        }
        return s
    }

    // MARK: simplified text written by the model

    /// Mainland terms of programming, after conversion. Only for answers, never for what the user said.
    private static let programmingTerms: [(String, String)] = words("""
    組件>元件 默認>預設 變量>變數 函數>函式 源代碼>原始碼 代碼>程式碼 運行>執行 調用>呼叫 數組>陣列 服務器>伺服器 接口>介面 數據庫>資料庫 數據>資料
    軟件>軟體 硬件>硬體 網絡>網路 信息>訊息 屏幕>螢幕 內存>記憶體 線程>執行緒 進程>行程 字符串>字串 異步>非同步 加載>載入 緩存>快取 依賴項>相依套件
    """)

    /// Only characters that exist in simplified writing alone are converted, so 里, 后 or 只 in good text stay.
    static func fromSimplified(_ text: String) -> String {
        let ambiguous = "里后只面干台松谷斗才卷系制准冲划回当向须朱辟采借叶吁"
        let original = Array(text)
        guard let hant = text.applyingTransform(StringTransform("Hans-Hant"), reverse: false).map(Array.init),
              let hans = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false).map(Array.init),
              hant.count == original.count, hans.count == original.count else { return repair(text) }
        var s = String(original.indices.map { hans[$0] == original[$0] && !ambiguous.contains(original[$0]) ? hant[$0] : original[$0] })
        s = s.replacingOccurrences(of: "拮據", with: "拮据")
        for (a, b) in programmingTerms { s = s.replacingOccurrences(of: a, with: b) }
        return repair(s)
    }
}
