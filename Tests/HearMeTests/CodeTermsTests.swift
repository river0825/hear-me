import XCTest
@testable import HearMe

/// File names, identifiers and commands must come out exactly as said.
final class CodeTermsTests: XCTestCase {
    private func prepare(_ s: String, dict: [String] = []) -> String {
        let store = CorrectionStore(url: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(UUID()).json"))
        return TextRules.prepare(s, localeId: "zh_TW", store: store, terms: dict + DevVocabulary.terms)
    }

    func testSoundAlikesOfDashboard() {
        for heard in ["dashball", "dishbal", "dashport", "dashbard"] {
            XCTAssertEqual(prepare("打開 \(heard) 看一下"), "打開 dashboard 看一下")
        }
        XCTAssertEqual(prepare("網站走 Cloutflertonnel 出去"), "網站走 Cloudflare Tunnel 出去")
    }

    func testRealEnglishWordsAreNotTechnicalTerms() {
        for s in ["改成 dark mode", "這段 text 太長", "在 note 裡寫", "約 brunch", "付 cash", "Cloudera 的文件", "把 list 排序"] {
            XCTAssertEqual(prepare(s), s)
        }
    }

    func testCodeIsLeftAlone() {
        for s in [
            "看 src/brunch.ts 跟 src/clientt/tets.py", "改 user_nmae 跟 MAX_RETRYS", "fetchOrders 不要改名",
            "orderService.ts 裡面的 getUserProfil", "加 --verbos 參數", "./scritps/biuld.sh 跑不起來",
            "打 git status", "跑 npm run build", "npm install react-dom@19.1.0", "在 api.github.com 上", "用 useMemoo 包起來",
        ] { XCTAssertEqual(prepare(s), s) }
    }

    func testSpokenSymbols() {
        XCTAssertEqual(prepare("欄位叫 user underscore id"), "欄位叫 user_id")
        XCTAssertEqual(prepare("欄位叫 created 底線 at"), "欄位叫 created_at")
        XCTAssertEqual(prepare("加上 dash dash verbose"), "加上 --verbose")
        XCTAssertEqual(prepare("打開 index dot HTML"), "打開 index.html")
        XCTAssertEqual(prepare("改 orderService 點 ts"), "改 orderService.ts")
        XCTAssertEqual(prepare("改 App 點 tsx"), "改 App.tsx")
        XCTAssertEqual(prepare("先 MPM run build"), "先 npm run build")
    }

    func testChineseWordsThatOnlySoundLikeSymbols() {
        for s in ["在 console 點 log 那一頁", "在 Chrome 點 CSS", "字下面加底線", "三點開會", "9 點 deploy", "重點 md 檔"] {
            XCTAssertEqual(prepare(s), s)
        }
    }

    func testDictionaryIdentifiers() {
        XCTAssertEqual(prepare("改 get user profile 這個函式", dict: ["getUserProfile"]), "改 getUserProfile 這個函式")
        XCTAssertEqual(prepare("改 order id 欄位", dict: ["order_id"]), "改 order id 欄位", "two short words are ordinary speech")
        XCTAssertEqual(prepare("IronNode 的首頁", dict: ["IronNote"]), "IronNote 的首頁")
        XCTAssertEqual(prepare("I phone him", dict: []), "I phone him")
        XCTAssertEqual(prepare("放在 git hub 上"), "放在 GitHub 上")
    }
}
