import Foundation

/// The one button a HUD can have.
enum HUDAction: Equatable {
    case fix, openPermission, openMicrophone, openModelSettings, revert, pasteAnyway
}

/// A message on the HUD: what happened, then what to do about it.
struct HUDNotice: Equatable {
    enum Kind { case ok, info, warning, permission, download }
    var kind: Kind
    var title: String
    var detail: String
    var seconds: TimeInterval
    var action: HUDAction?

    init(_ kind: Kind = .ok, title: String, detail: String = "", seconds: TimeInterval, action: HUDAction? = nil) {
        (self.kind, self.title, self.detail, self.seconds, self.action) = (kind, title, detail, seconds, action)
    }

    var spoken: String { detail.isEmpty ? title : "\(title)，\(detail.replacingOccurrences(of: " → ", with: "改成"))" }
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
    static let modelPreparing = HUDNotice(.download, title: "Apple Intelligence 還在準備",
                                          detail: "macOS 正在下載需要的檔案，看不到進度。\n原文沒有變。語音聽寫照常能用，好了會通知你。", seconds: 12, action: .openModelSettings)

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
