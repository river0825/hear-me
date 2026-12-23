import XCTest
@testable import HearMe

final class TaiwanTextTests: XCTestCase {
    private func check(_ pairs: [(String, String)], file: StaticString = #filePath, line: UInt = #line) {
        for (input, want) in pairs { XCTAssertEqual(TaiwanText.repair(input), want, file: file, line: line) }
    }

    /// Left: what the zh_TW recognizer really returned for `say -v Meijia` clips (docs/evidence/Q1068/REPORT.md).
    func testRecognizerOutputIsRepaired() {
        check([
            ("把郵標移到界麵上麵", "把游標移到介面上面"),
            ("使用者界麵的裏麵和外麵都要改下麵的頁麵跟後麵的畫麵也一起看方麵跟錶麵。", "使用者介面的裡面和外面都要改下面的頁面跟後面的畫面也一起看方面跟表面。"),
            ("這個方麵跟另一方麵當麵見麵全麵片麵平麵地麵書麵桌麵。", "這個方面跟另一方面當面見面全面片面平面地面書面桌面。"),
            ("麵試麵對麵積麵前麵子麵臨麵談。", "面試面對面積面前面子面臨面談。"),
            ("錶格錶示代錶報錶手錶戴在手上錶單發錶。", "表格表示代表報表手錶戴在手上表單發表。"),
            ("係統關係聯係體係係列沒關係。", "系統關係聯繫體系系列沒關係。"),
            ("重覆復製復雜回覆恢復答復。", "重複複製複雜回覆恢復答覆。"),
            ("製作製造控製製度限製機製。", "製作製造控制制度限制機制。"),
            ("隻要隻有一隻貓不隻是。", "只要只有一隻貓不只是。"),
            ("註意關註註冊註解備註註音。", "注意關注註冊註解備註注音。"),
            ("麵闆模闆版本平闆看闆黑闆老闆地闆", "面板模板版本平板看板黑板老闆地板"),
            ("時鐘 日歷 行事歷 歷史記錄履歷", "時鐘 日曆 行事曆 歷史記錄履歷"),
            ("簽名標簽簽到書簽。", "簽名標籤簽到書籤。"),
        ])
    }

    func testReportedWordsInOneSentence() {
        check([("設定的界麵上麵，遊標旁邊顯示以貼上", "設定的介面上面，游標旁邊顯示已貼上")])
    }

    func testMainlandWording() {
        check([
            ("這段錶達不夠清楚", "這段表達不夠清楚"),
            ("公司網絡斷了，網絡設定要重來", "公司網路斷了，網路設定要重來"),
        ])
        XCTAssertEqual(TaiwanText.repair("公司網絡", localeId: "zh_HK"), "公司網絡")
    }

    func testLegitimateTextIsUntouched() {
        for s in [
            "訂單從官網絡繹不絕", "經絡", "聯絡網路管理員",
            "我想吃牛肉麵和麵包", "這碗麵對我來說太鹹", "吃麵前先洗手", "桌上麵包很多", "外麵粉", "拉麵泡麵乾麵涼麵",
            "可以貼上", "所以貼上去", "你可以經過那裡", "以經濟為主", "以經驗來說",
            "線上遊戲", "地下遊樂園", "旅遊", "手機製造商", "控製造成本", "開頭發現問題", "管理發布流程", "統一處理發票",
            "這隻有點大", "兩隻要送洗", "今日歷史", "結合並且上線", "整合並發布", "目標簽約", "證書簽名", "皇後面",
            "手錶錶面", "關係", "老闆", "回覆", "雜誌日誌標誌", "蘿蔔", "長征", "介面上面裡面",
        ] { XCTAssertEqual(TaiwanText.repair(s), s) }
    }

    func testWatchDialKeepsWatchCharacter() {
        check([("幫我換手錶的錶麵", "幫我換手錶的錶面"), ("桌子的錶麵", "桌子的表面")])
    }

    func testOnlyTaiwanMandarin() {
        XCTAssertEqual(TaiwanText.repair("界麵", localeId: "zh_HK"), "界麵")
        XCTAssertEqual(TaiwanText.repair("界麵", localeId: "zh-TW"), "介面")
        XCTAssertEqual(TaiwanText.repair("ship it", localeId: "en_US"), "ship it")
    }

    func testIdempotent() {
        let once = TaiwanText.repair("界麵裏麵錶格復製隻要註意遊標")
        XCTAssertEqual(TaiwanText.repair(once), once)
    }
}
