import Foundation

/// What a button on the HUD does. `.redo` opens the menu with languages and tones and stands beside another one.
enum HUDAction: Equatable {
    case fix, openPermission, openMicrophone, openModelSettings, revert, pasteAnyway, restore, redo
    /// A word of the user's that was put in, by how it is written. `moreWords` opens a menu with the others.
    case takeBack(String), putBack(String), moreWords
    /// The answers to the word about learning.
    case learn, learnWithoutReading, learnNothing
}

/// A message on the HUD: what happened, then what to do about it.
struct HUDNotice: Equatable {
    enum Kind { case ok, info, warning, permission, download }
    var kind: Kind
    var title: String
    var detail: String
    var seconds: TimeInterval
    var action: HUDAction?
    /// It is about the text that was pasted: another language or tone can be chosen from here.
    var offersRedo = false

    init(_ kind: Kind = .ok, title: String, detail: String = "", seconds: TimeInterval, action: HUDAction? = nil, offersRedo: Bool = false) {
        (self.kind, self.title, self.detail, self.seconds, self.action, self.offersRedo) = (kind, title, detail, seconds, action, offersRedo)
    }

    var spoken: String {
        let how = ModelLanguages.spoken(detail).replacingOccurrences(of: " → ", with: "改成").replacingOccurrences(of: "⌘V", with: "Command V")
        return (detail.isEmpty ? title : "\(title)，\(how)") + (action == .openModelSettings ? "可以從選單列的 Hear Me 打開設定。" : "")
    }
}

/// Why a dictation could not start, beyond what the microphone and the recogniser report themselves.
enum DictationError: Error { case noSelection, startTimeout }

extension HUDNotice {
    static let nothingHeard = HUDNotice(.info, title: "沒聽到內容", seconds: 3)
    static let nothingLeft = HUDNotice(.info, title: "沒有可以貼上的字", seconds: 3)
    static let commandCancelled = HUDNotice(.info, title: "已取消，原文沒有變", seconds: 3)
    static let selectionTooLong = HUDNotice(.warning, title: "選取的文字太長", detail: "原文沒有變。只選要改的那一段，再說一次。", seconds: 8)
    static let editFailed = HUDNotice(.warning, title: "這次沒有改成", detail: "原文沒有變。換個說法再試一次。", seconds: 8)
    /// macOS downloads the model by itself and tells apps neither how far it is nor how long it takes.
    static var modelPreparing: HUDNotice { waiting("現在還不能改選取的文字") }
    /// The same, found out only after the user said what to change.
    static var modelPreparingAfterSpeaking: HUDNotice { waiting("現在還不能改選取的文字", "原文沒有變。") }
    private static func waiting(_ title: String, _ before: String = "") -> HUDNotice {
        let why = Polisher.waiting ?? .same
        return HUDNotice(why.isDownloading ? .download : .info, title: title, detail: before + why.advice, seconds: 15, action: why.canOpenSettings ? .openModelSettings : nil)
    }

    /// Another language or tone was asked for, and there is no model to make it. nil: there is.
    static var cannotRedo: HUDNotice? {
        if Polisher.waiting != nil { return waiting("現在還不能翻譯或換語氣", "已貼上的沒有變。") }
        guard let why = Polisher.whyUnavailable else { return nil }
        return why.canOpenSettings
            ? HUDNotice(.info, title: why.text.trimmingCharacters(in: ["。"]), detail: "翻譯和換語氣要用到它。已貼上的沒有變。", seconds: 15, action: .openModelSettings)
            : HUDNotice(.info, title: "這台 Mac 不能翻譯或換語氣", detail: "它不支援 Apple Intelligence。語音聽寫照常能用。", seconds: 8)
    }

    static func modelReady(hotkey: String) -> HUDNotice {
        HUDNotice(title: "Apple Intelligence 可以用了", detail: "選取一段文字，按住 ⇧ 加 \(hotkey)，說要怎麼改。", seconds: 8)
    }

    static func cancelled(_ heard: String) -> HUDNotice {
        HUDNotice(.info, title: "已取消，沒有貼上", detail: "「\(heard)」", seconds: 6, action: .pasteAnyway)
    }

    static func startFailed(_ error: Error) -> HUDNotice {
        switch error {
        case CaptureError.noInputDevice:
            return HUDNotice(.warning, title: "這台 Mac 沒有麥克風", detail: "接上麥克風或耳機，再按一次快捷鍵。", seconds: 6)
        case CaptureError.microphoneDenied:
            return HUDNotice(.permission, title: "Hear Me 不能用麥克風", detail: "到系統設定允許「麥克風」，再按一次快捷鍵。", seconds: 15, action: .openMicrophone)
        case CaptureError.engine:
            return HUDNotice(.warning, title: "麥克風沒有啟動", detail: "可能剛換了耳機或麥克風。再按一次試試。", seconds: 6)
        case DictationError.noSelection:
            return HUDNotice(.info, title: "沒有選取文字", detail: "先選一段文字，再按住 ⇧ 加快捷鍵說指令。", seconds: 6)
        case DictationError.startTimeout:
            return HUDNotice(.warning, title: "聽寫沒有啟動", detail: "聽寫用的語言檔可能還在下載。過一會再按一次。", seconds: 6)
        case TranscribeError.modelMissing(let locale):
            let name = Locale(identifier: "zh_Hant_TW").localizedString(forIdentifier: locale) ?? locale
            return HUDNotice(.download, title: "聽寫用的語言檔還在下載", detail: "macOS 正在下載「\(name)」。過一會再按一次。", seconds: 8)
        case TranscribeError.localeUnsupported:
            return HUDNotice(.warning, title: "這台 Mac 不能聽寫這個語言", detail: "到設定換一個聽寫語言。", seconds: 8)
        case TranscribeError.noAudioFormat:
            return HUDNotice(.warning, title: "聽寫沒有啟動", detail: "換一個麥克風，再試一次。", seconds: 8)
        default:
            return HUDNotice(.warning, title: "聽寫沒有啟動", detail: "過一會再按一次快捷鍵。", seconds: 6)
        }
    }
}
