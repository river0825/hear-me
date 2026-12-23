import XCTest
@testable import HearMe

final class PromptTextTests: XCTestCase {
    private let letters = { (s: String) in String(PromptText.content(s)) }

    func testSentencesTheModelDroppedOrChangedStay() {
        let raw = "首頁很慢我想要加快取不要改 orderService.ts 不要加新的套件最後跑一下 npm run build"
        let got = PromptText.split(raw, proposed: ["首頁很慢。", "我想要加快取。", "請不要修改服務。", "最後跑一下 npm run build。"])
        XCTAssertEqual(got, ["首頁很慢。", "我想要加快取。", "不要改 orderService.ts 不要加新的套件。", "最後跑一下 npm run build。"])
        XCTAssertEqual(letters(got.joined()), letters(raw))
    }

    func testNothingIsLostWhateverTheModelSays() {
        let raw = "先看 ./scripts/run.sh 的輸出，然後加上 --verbose 再跑一次。為什麼 C++ 那邊會失敗"
        for proposed in [[], ["完全不同的話"], ["先看。", "再跑一次。"], [raw], ["為什麼 C++ 那邊會失敗？", "先看"]] {
            let got = PromptText.split(raw, proposed: proposed).joined()
            XCTAssertEqual(letters(got).filter { $0 != "然" && $0 != "後" }, letters(raw).filter { $0 != "然" && $0 != "後" }, "\(proposed)")
            for t in ["./scripts/run.sh", "--verbose", "C++"] { XCTAssertTrue(got.contains(t), got) }
        }
    }

    func testOnlyPunctuationIsTakenFromTheModel() {
        XCTAssertEqual(PromptText.punctuate("不要改 config.json 因為測試在用", like: "不要改 config json，因為測試在用。"), "不要改 config.json，因為測試在用。")
        XCTAssertEqual(PromptText.finish("那個我現在在做訂單"), "我現在在做訂單。")
        XCTAssertEqual(PromptText.finish("那個按鈕壞了"), "那個按鈕壞了。")
        XCTAssertEqual(PromptText.finish("然後跑測試"), "跑測試。")
    }

    func testLongTextIsCutAtPunctuation() {
        let s = String(repeating: "這一段在說明訂單頁的狀況，", count: 40)
        let parts = PromptText.chunks(s)
        XCTAssertGreaterThan(parts.count, 1)
        XCTAssertEqual(parts.joined(), s)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 220 })
    }

    func testSelfCorrections() {
        XCTAssertNotNil(PromptText.correction(in: "五分鐘內不要重複抓不對改成十分鐘好了"))
        XCTAssertNotNil(PromptText.correction(in: "先部署到 production 不對先部署到 staging"))
        for s in ["顯示的金額不對", "金額不對要看一下稅率", "按鈕放左邊不是放右邊", "哪裡不對"] { XCTAssertNil(PromptText.correction(in: s), s) }
        let said = "加一個 cache，五分鐘內不要重複抓，不對改成十分鐘好了。"
        XCTAssertTrue(PromptText.acceptsCorrection(said, "加一個 cache，十分鐘內不要重複抓。"))
        XCTAssertFalse(PromptText.acceptsCorrection(said, "加一個 cache，五分鐘內不要重複抓。"), "kept the old value")
        XCTAssertFalse(PromptText.acceptsCorrection(said, "十分鐘。"), "lost the request")
        XCTAssertFalse(PromptText.acceptsCorrection(said, "加一個快取，十分鐘內不要重複抓。"), "made up a word")
    }

    func testTranslationsHaveToKeepNamesAndNumbers() {
        XCTAssertTrue(PromptText.acceptsTranslation("Do not rename fetchOrders in orderService.ts.", of: "orderService.ts 的 fetchOrders 不要改名。"))
        XCTAssertFalse(PromptText.acceptsTranslation("Do not rename the function.", of: "fetchOrders 不要改名。"))
        XCTAssertTrue(PromptText.acceptsTranslation("Do not refetch within ten minutes.", of: "十分鐘內不要重複抓。"))
        XCTAssertFalse(PromptText.acceptsTranslation("Do not refetch within five minutes.", of: "十分鐘內不要重複抓。"))
        XCTAssertFalse(PromptText.acceptsTranslation("Check to run at the end. Line: Run it.", of: "最後跑一下。"))
        XCTAssertEqual(PromptText.number("二十五"), 25)
        XCTAssertEqual(PromptText.number("十"), 10)
    }

    func testLayout() {
        var d = PromptDraft(lines: [
            PromptLine(text: "登入頁會卡住。", section: .context), PromptLine(text: "送出時按鈕先停用。", section: .goal),
            PromptLine(text: "不要動 API。", section: .constraint), PromptLine(text: "跑測試。", section: .verify),
        ])
        XCTAssertEqual(d.text(oneLine: true), "目標：送出時按鈕先停用。 | 背景：登入頁會卡住。 | 限制：不要動 API。 | 驗收：跑測試。")
        XCTAssertEqual(d.text(oneLine: false).split(separator: "\n").count, 4)
        XCTAssertEqual(PromptText.withoutTitles(d.text(oneLine: true)), "送出時按鈕先停用。登入頁會卡住。不要動 API。跑測試。")
        XCTAssertEqual(PromptText.withoutTitles(d.text(oneLine: false)), "送出時按鈕先停用。\n登入頁會卡住。\n不要動 API。\n跑測試。")
        d.englishTitles = true
        XCTAssertTrue(d.text(oneLine: true).hasPrefix("Goal: 送出"))
        XCTAssertEqual(PromptText.withoutTitles("這首歌的背景：很好"), "這首歌的背景：很好")
        // Not worth titles: one sentence, one kind, or no labels.
        XCTAssertEqual(PromptDraft(lines: [PromptLine(text: "修閃退。", section: .goal)]).text(oneLine: true), "修閃退。")
        XCTAssertEqual(PromptDraft(lines: [PromptLine(text: "修閃退。", section: .goal), PromptLine(text: "加圖示。", section: .goal)]).text(oneLine: false), "修閃退。加圖示。")
    }

    func testSectionsFromWording() {
        let expected: [(String, PromptSection?)] = [
            ("我現在在做訂單的 dashboard。", .context), ("目前每次打開都重新抓資料，所以很慢。", .context),
            ("我想要加一個 cache。", .goal), ("幫我看一下為什麼 CI 一直失敗。", .goal), ("現在幫我改首頁。", nil),
            ("還有 orderService.ts 裡面的 fetchOrders 函式不要改名字。", .constraint), ("先不要改程式碼。", .constraint),
            ("別的地方也在用。", nil), ("最後要確認切換日期的時候圖表還是會更新。", .verify), ("跑一下 npm run build。", .verify),
            ("改完跑一下測試。", .verify), ("確認為什麼會失敗。", nil), ("登入頁會卡住。", .context), ("是不是 Node 版本的問題。", .goal), ("如果失敗要顯示錯誤。", nil),
            ("The login button does nothing.", .context),
            ("Don't touch config.json.", .constraint), ("And then run npm test.", .verify), ("I want a spinner.", .goal),
        ]
        for (s, want) in expected { XCTAssertEqual(PromptText.section(of: s), want, s) }
    }

    func testClausesThatAreRequestsOfTheirOwn() {
        XCTAssertEqual(PromptText.clauses("不要動到後端的 API，改完跑一下測試。"), ["不要動到後端的 API，", "改完跑一下測試。"])
        XCTAssertEqual(PromptText.clauses("是不是 Node 版本的問題先不要改程式碼。"), ["是不是 Node 版本的問題", "先不要改程式碼。"])
        XCTAssertEqual(PromptText.clauses("fetchOrders 函式不要改名字，因為別的地方也在用。").count, 1)
        XCTAssertEqual(PromptText.clauses("不對改成 10 分鐘好了還有名字不要改。").count, 2)
        XCTAssertEqual(PromptText.clauses("資料庫裡還有舊的資料。").count, 1)
    }

    func testShortCommandsStayCommands() async {
        for s in ["git status", "npm run build", "yes", "/compact"] {
            let d = await PromptBuilder.build(s, english: true)
            XCTAssertEqual(d.text(oneLine: true), s)
        }
        XCTAssertFalse(PromptText.isShortCommand("看 git status"))
    }
}
