import Foundation
import FoundationModels

/// Apple Intelligence needs the Mac and Siri in the same language, and without that the model never gets ready.
/// macOS does not tell apps, so this reads the two settings. Only read, never written and never logged.
enum ModelLanguages {
    struct Mismatch: Equatable {
        /// Names in Chinese, 繁體中文 and 英文.
        var mac: String, siri: String

        var advice: String {
            "Mac 是\(mac)，Siri 是\(siri)，兩個要一樣才能用 Apple Intelligence。到「\(ModelLanguages.path)」改成\(mac)。改完可能要等模型重新下載，好了會通知你。"
        }
    }

    static let path = "系統設定 → Apple Intelligence 與 Siri → 語言"
    /// Read out, an arrow says nothing.
    static func spoken(_ s: String) -> String {
        s.replacingOccurrences(of: "到「\(path)」，", with: "打開系統設定，選 Apple Intelligence 與 Siri，再選語言，")
            .replacingOccurrences(of: "到「\(path)」", with: "打開系統設定，選 Apple Intelligence 與 Siri，再選語言，")
            .replacingOccurrences(of: "到「系統設定 → Apple Intelligence 與 Siri」打開它", with: "打開系統設定，選 Apple Intelligence 與 Siri，打開它")
    }

    /// What to say while the model is not ready, from as much as is known.
    enum Status: Equatable {
        case differ(Mismatch)
        /// One of the two could not be read.
        case unknown
        case same
        /// The name of the Mac's language. The model never comes.
        case unsupported(String)

        var advice: String {
            switch self {
            case .differ(let m): return m.advice
            case .unknown: return "可能還在下載，也可能是 Siri 和 Mac 的語言不一樣。到「\(ModelLanguages.path)」，把 Siri 改成和 Mac 一樣。好了會通知你。"
            case .same: return "macOS 還在準備 Apple Intelligence，可能正在下載，看不到進度。讓 Mac 連上網路、接上電源，並留足夠的儲存空間。好了會通知你。"
            case .unsupported(let name): return "Mac 現在是「\(name)」，Apple Intelligence 還不支援這個語言。語音聽寫照常能用。"
            }
        }
        var canOpenSettings: Bool { if case .unsupported = self { return false } else { return true } }
        var isDownloading: Bool { self == .same }
    }

    static func status(_ mac: String?, _ siri: String?, supported: Set<String> = supported, supportIsKnown: Bool = supportIsKnown) -> Status {
        if let m = mismatch(mac, siri, supported: supported) { return .differ(m) }
        if supportIsKnown, let a = mac.flatMap(key), !supported.contains(a), let name = name(a) { return .unsupported(name) }
        return differ(mac, siri) == false ? .same : .unknown
    }

    /// Tests only: (Mac, Siri).
    static var pretend: (mac: String?, siri: String?)?

    /// Read again every time: the user may just have changed it.
    static func read() -> (mac: String?, siri: String?) {
        if let pretend { return pretend }
        let mac = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        let siri = "com.apple.assistant.backedup" as CFString
        CFPreferencesAppSynchronize(siri)
        return (mac?.first, CFPreferencesCopyAppValue("Session Language" as CFString, siri) as? String)
    }

    /// nil when either cannot be read, or when it is not certain: nobody should be sent to change the wrong thing.
    static func differ(_ mac: String?, _ siri: String?) -> Bool? {
        guard let a = mac.flatMap(key), let b = siri.flatMap(key) else { return nil }
        return a != b
    }

    static func mismatch(_ mac: String?, _ siri: String?, supported: Set<String> = supported) -> Mismatch? {
        guard differ(mac, siri) == true, let a = mac.flatMap(key), let b = siri.flatMap(key), supported.contains(a),
              let macName = name(a), let siriName = name(b) else { return nil }
        return Mismatch(mac: macName, siri: siriName)
    }

    /// Language and script ("zh-Hant"), not the region: en-US and en-GB count as the same.
    static func key(_ identifier: String) -> String? {
        let l = Locale.Language(identifier: Locale.Language(identifier: identifier).maximalIdentifier)
        // Cantonese is one language to Siri and another to the Mac; whether they match is not known.
        guard let code = l.languageCode, code.isISOLanguage, code != "yue", let script = l.script else { return nil }
        return "\(code.identifier)-\(script.identifier)"
    }

    private static func name(_ key: String) -> String? {
        let code = key.hasPrefix("zh") ? key : String(key.prefix { $0 != "-" })
        return Locale(identifier: "zh_Hant_TW").localizedString(forIdentifier: code)
    }

    private static let told = Set(SystemLanguageModel.default.supportedLanguages.compactMap { key($0.minimalIdentifier) })
    static var supportIsKnown: Bool { !told.isEmpty }
    /// The list from support.apple.com/121115, for when the model does not say.
    static let supported: Set<String> = told.isEmpty
        ? Set(["da", "nl", "en", "fr", "de", "it", "nb", "pt", "es", "sv", "tr", "zh-Hans", "zh-Hant", "ja", "ko", "vi"].compactMap(key)) : told
}
