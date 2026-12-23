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

    /// Design review 1: "third, remove the link" ended up under 限制, and one request was read as another.
    func testARequestCutAwayFromTheRestrictionAfterIt() {
        XCTAssertEqual(PromptText.clauses("你先找原因再修資料庫的欄位不要改。"), ["你先找原因再修", "資料庫的欄位不要改。"])
        XCTAssertEqual(PromptText.clauses("先找原因再修登入頁。").count, 1)
    }

    func testWhatMustNotChangeIsNotGluedToTheWork() {
        XCTAssertEqual(PromptText.clauses("補一個測試確認中文標題寄得出去資料庫的欄位不要改。"), ["補一個測試確認中文標題寄得出去", "資料庫的欄位不要改。"])
        XCTAssertEqual(PromptText.clauses("不要弄壞改好之後截圖。"), ["不要弄壞", "改好之後截圖。"])
        for whole in ["圖片的檔名不要動。", "登入頁面的按鈕顏色不要改。", "不要動桌機的版面。", "不要改資料庫的欄位。"] {
            XCTAssertEqual(PromptText.clauses(whole), [whole])
        }
    }

    func testABugReportIsNotACorrection() {
        XCTAssertNil(PromptText.correction(in: "列表現在顯示三筆不對應該是五筆"))
    }

    func testAStretchThatWasNotCutIsNoticed() {
        XCTAssertTrue(PromptText.isRunOn("登入頁在手機上會跑版按鈕被切掉我想要改成一欄不要動桌機版改完用手機寬度看一下有沒有問題"))
        XCTAssertFalse(PromptText.isRunOn("登入頁在手機上會跑版，按鈕被切掉，我想要改成一欄，不要動桌機版。"))
        XCTAssertFalse(PromptText.isRunOn("Please look at the login page and tell me why the button is cut off on small phones."))
    }

    func testCleanupThatLosesSomethingIsRefused() {
        let raw = "首頁很慢不要改 orderService.ts 也不要加套件"
        XCTAssertTrue(PromptText.acceptsCleanup("首頁很慢，不要改 orderService.ts，也不要加套件。", of: raw))
        XCTAssertFalse(PromptText.acceptsCleanup("首頁很慢，不要改 orderService.ts，加套件。", of: raw))
        XCTAssertFalse(PromptText.acceptsCleanup("首頁很慢，不要改服務，也不要加套件。", of: raw))
        XCTAssertFalse(PromptText.acceptsCleanup("", of: raw))
    }

    func testAStretchThatCouldNotBeCutNeverClaimsToBeTidied() async {
        let raw = "登入頁在手機上會跑版按鈕被切掉我想要改成一欄不要動桌機版改完用手機寬度看一下有沒有問題"
        // No time for the model: nothing is cut.
        let said = await PromptBuilder.build(raw, english: false, seconds: 0)
        XCTAssertFalse(said.usedModel)
        XCTAssertEqual(letters(said.text(oneLine: true)), letters(raw))
        let tidy = "登入頁在手機上會跑版，按鈕被切掉。我想要改成一欄，不要動桌機版，改完用手機寬度看一下有沒有問題。"
        let cleaned = await PromptBuilder.build(raw, english: false, seconds: 0) { _ in tidy }
        XCTAssertEqual(cleaned.text(oneLine: true), tidy)
        XCTAssertTrue(cleaned.usedModel)
        let lost = await PromptBuilder.build(raw, english: false, seconds: 0) { _ in "登入頁改成一欄。" }
        XCTAssertFalse(lost.usedModel)
        XCTAssertEqual(letters(lost.text(oneLine: true)), letters(raw))
    }

    func testCorrectionsWithoutTheModel() {
        for (said, want) in [
            ("重試次數設成三次不對五次好了超過就顯示錯誤", "重試次數設成五次，超過就顯示錯誤"),
            ("逾時改成三十秒，不對，改成二十秒。", "逾時改成二十秒。"),
            ("按鈕改成紅色不對藍色", "按鈕改成藍色"),
            ("先做登入頁說錯了先做註冊頁", "先做註冊頁"),
        ] { XCTAssertEqual(PromptText.applyCorrections(said), want) }
        for kept in ["列表顯示三筆不對應該是五筆", "點三次數字不對五次才正常", "這個寫法不對先看一下", "三個檔案不對五筆資料也錯", "改成紅色之後畫面不對"] {
            XCTAssertEqual(PromptText.applyCorrections(kept), kept)
        }
    }

    func testARestrictionWithNoObjectStaysWithItsSentence() {
        XCTAssertEqual(PromptText.joinBareRestrictions(["訂單的計算。", "不要動。", "跑測試。"]), ["訂單的計算，不要動。", "跑測試。"])
        XCTAssertEqual(PromptText.joinBareRestrictions(["改標題。", "不要動資料庫。"]), ["改標題。", "不要動資料庫。"])
    }

    func testNumberedItemsStayTogetherAndGuessesNeedTheWords() {
        XCTAssertEqual(PromptText.sections(of: ["第一，標題放大。", "第二，按鈕靠右。", "第三，拿掉輪播圖。"], guessed: [.context, .goal, .constraint]), [.goal, .goal, .goal])
        XCTAssertEqual(PromptText.sections(of: ["記得更新文件。", "欄位名稱維持原樣。"], guessed: [.constraint, .constraint]).first, .goal)
        XCTAssertEqual(PromptText.sections(of: ["你看一下 banner 那個元件把高度改成跟著比例走，不要弄壞。", "所以我想說是不是等使用者停下來再送。", "這樣後端會被打爆。"], guessed: [.constraint, .context, .context]), [.goal, .goal, .context])
        XCTAssertEqual(PromptText.sections(of: ["所以我想說是不是等使用者停下來再送。", "最後開兩個分頁試一下。"], guessed: nil), [.goal, .verify])
    }

    func testTheHUDSaysWhatHappened() {
        var r = PasteReport()
        r.replaced = true
        XCTAssertEqual(r.title, "已換掉選取的文字")
        XCTAssertEqual(r.note, "按 ⌘Z 可以復原。")
    }
}
