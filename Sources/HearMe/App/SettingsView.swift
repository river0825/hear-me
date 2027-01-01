import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var words: MyWords
    private let openWords: (MyWordsModel.Tab) -> Void
    /// Taller only for the evidence picture.
    private let height: CGFloat
    @State private var newBundleId = ""
    @State private var newTone: Tone = .general

    init(_ words: MyWords, height: CGFloat = 720, openWords: @escaping (MyWordsModel.Tab) -> Void = { _ in }) {
        (settings, self.words, self.height, self.openWords) = (words.settings, words, height, openWords)
    }

    // MARK: 我的詞

    private var wordsSection: some View {
        Section("我的詞") {
            Toggle("自動記住我的詞", isOn: $settings.learnsWords)
            Text(settings.learnsWords
                 ? "常說、但不確定怎麼寫的詞會先問你，你選了才會用。只存詞、你改掉的錯字、次數、日期、用在哪些 App，和常一起出現的詞；不存句子和錄音，都留在這台 Mac。"
                 : "關著：不會自動記新的，自動記住的也先不用，但還留著，再打開就接著用。你自己加的、在「改這句」按「記住」的，照常會換。\n要刪掉，打開「我的詞」，按「清除」。")
                .font(.system(size: 12))
            Toggle("貼上後回頭讀，看我改了哪些字", isOn: $settings.readsBack).disabled(!settings.learnsWords).padding(.leading, 20)
                .accessibilityHint("只讀 Hear Me 剛貼上的那一段")
            Text(settings.learnsWords
                 ? "貼上後 1 分鐘內，只讀 Hear Me 剛貼上的那一段，不讀也不存其他文字。同一個詞同樣改兩次就記住。密碼欄位、終端機一律不讀。\n關掉後，在「改這句」改的照樣會記住。"
                 : "「自動記住」關著時不會讀。")
                .font(.system(size: 12)).padding(.leading, 20)
            if settings.learnsWords, !settings.wordsNewsSeen {
                HStack {
                    Text("還沒開始：下次貼上時會先告訴你。").font(.system(size: 12))
                    Spacer()
                    Button("現在開始") { settings.sawWordsNews() }
                }
            }
            HStack(spacing: 4) {
                if words.isBroken { Text("讀不到記住的詞") } else {
                    let n = words.rows.count, asked = words.toConfirm.count
                    Text(n > 0 ? "已記住 \(n) 個" : asked > 0 ? "還沒有記住的詞" : "還沒有詞")
                    if asked > 0 { Button("\(asked) 個待確認") { openWords(.asked) }.buttonStyle(.link) }
                }
                Spacer()
                Button("打開「我的詞」…") { openWords(.known) }
            }
        }
    }

    var body: some View {
        Form {
            Section("快捷鍵") {
                Picker("按住說話", selection: $settings.hotkey) {
                    ForEach(HotkeyChoice.allCases) { Text($0.label).tag($0) }
                }
                Text("按住說、放開就貼上；快速點一下會一直聽，再點一下結束。\n用 fn 鍵時，建議到「系統設定 → 鍵盤 → 按下 🌐 鍵時」改成「不做任何動作」。")
                    .font(.system(size: 12))
                Text("先選取文字，再按住 ⇧ 加快捷鍵說話：\n• 說「改短一點」：小視窗先給你看改好的內容，按 Enter 才換掉原文。\n• 問「這個錯誤是什麼意思」：小視窗回答，不動原文。\n終端機裡的文字不能換掉，只能複製改好的內容。")
                    .font(.system(size: 12))
                Picker("改上一句", selection: $settings.fixHotkey) {
                    ForEach(FixHotkeyChoice.allCases) { Text($0.label).tag($0) }
                }
                if settings.fixHotkeyTaken {
                    Label("這組快捷鍵已被占用，請換一組。", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
                Text(settings.redoHotkeyTaken ? "⌃⌥⌘R 已被別的 App 占用。翻譯或換語氣請從選單列的 Hear Me 選。"
                     : "剛貼上的要翻譯或換語氣，按 ⌃⌥⌘R。上面選「關閉」時，這組也會關。").font(.system(size: 12))
            }
            Section("語音") {
                Picker("辨識語言", selection: $settings.speechLocale) {
                    ForEach(SpeechLocaleOption.all) { Text($0.label).tag($0.id) }
                }
                Picker("第二語言（自動偵測）", selection: $settings.secondaryLocale) {
                    Text("關閉").tag("")
                    ForEach(SpeechLocaleOption.all.filter { $0.id != settings.speechLocale }) { Text($0.label).tag($0.id) }
                }
                Text("辨識與整理都在這台電腦上完成，不會上傳。第一次用某個語言會先下載模型。\n開第二語言時兩個模型同時聽同一段聲音，放開後用信心分數挑一個，整句英文就不會被中文模型打成亂碼；多用一點 CPU。")
                    .font(.system(size: 12))
            }
            Section("整理") {
                Toggle("用 AI 整理（去填充詞、改口只留最後、補標點、自動條列）", isOn: $settings.polishEnabled)
                Picker("預設語氣", selection: $settings.defaultTone) {
                    ForEach(Tone.forEveryApp) { Text($0.label).tag($0) }
                }
                Picker("輸出語言", selection: $settings.outputLanguage) {
                    ForEach(OutputLanguage.allCases) { Text($0.label).tag($0) }
                }
                if settings.outputLanguage != .same {
                    Text("翻譯可能有錯，送出前請看一下。語氣是「照打」的 App，或「用 AI 整理」關著時，不會翻譯。").font(.system(size: 12))
                }
                Toggle("AI 提示輸出英文", isOn: $settings.promptInEnglish).disabled(!settings.polishEnabled)
                Text("「AI 提示」用在終端機、VS Code、Claude 這類 App：把你說的話分成目標、背景、限制、驗收，只有你說過的段落才會出現。要換用哪些 App，看下面的「每個 App 的語氣」。翻成英文可能有錯，送出前請看一下。")
                    .font(.system(size: 12))
                Toggle("貼上後把剪貼簿還原", isOn: $settings.restoreClipboard)
                Toggle("晶晶體：修英文技術詞拼字（內建開發用語＋我的詞），中英之間加空格", isOn: $settings.devVocabulary)
                LabeledContent("裝置端模型") { Text(Polisher.availability).foregroundStyle(.secondary) }
                if let languages = Polisher.languageMismatch {
                    Text(languages.advice + "Siri 之後也會改用\(languages.mac)。").font(.system(size: 12))
                    Button("打開系統設定") { Permissions.openModelSettings() }
                }
            }
            Section("每個 App 的語氣") {
                ForEach($settings.appTones) { $rule in
                    if let name = shownName(rule) {
                        HStack(spacing: 8) {
                            icon(rule.bundleId)
                            Text(name).lineLimit(1).help(rule.bundleId).frame(maxWidth: .infinity, alignment: .leading)
                            Picker("\(name) 的語氣", selection: $rule.tone) { ForEach(Tone.allCases) { Text($0.label).tag($0) } }
                                .labelsHidden().frame(width: 230, alignment: .trailing)
                            Button {
                                settings.appTones.removeAll { $0.id == rule.id }
                            } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).help("移除").accessibilityLabel("移除 \(name) 的語氣")
                        }
                    }
                }
                HStack {
                    TextField("加入 App", text: $newBundleId, prompt: Text("bundle id")).font(.body.monospaced())
                    Picker("新 App 的語氣", selection: $newTone) { ForEach(Tone.allCases) { Text($0.label).tag($0) } }
                        .labelsHidden().frame(width: 230, alignment: .trailing)
                    Button {
                        let id = newBundleId.trimmingCharacters(in: .whitespaces)
                        guard !id.isEmpty else { return }
                        settings.appTones.removeAll { $0.bundleId.caseInsensitiveCompare(id) == .orderedSame }
                        settings.appTones.append(AppToneRule(bundleId: id, tone: newTone))
                        newBundleId = ""
                    } label: { Image(systemName: "plus.circle") }
                        .buttonStyle(.borderless).help("加入").accessibilityLabel("加入這個 App 的語氣")
                        .disabled(newBundleId.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                let hidden = settings.appTones.count { shownName($0) == nil }
                Text((hidden > 0 ? "另外 \(hidden) 個 App 也有預設語氣，安裝後會出現在這裡。\n" : "") + "沒列出的 App 用「預設語氣」。\n要加入 App，先查它的 bundle id：在「終端機」輸入 osascript -e 'id of app \"Notes\"'（換成 App 的英文名稱），會得到像 com.apple.Notes 的一串字。結尾是「.」時，開頭相同的 App 都算。")
                    .font(.system(size: 12)).textSelection(.enabled)
                HStack {
                    Button("終端機和寫程式的 App 都用 AI 提示") { settings.usePromptsInCodingApps() }.disabled(settings.allPromptAppsUsePrompts)
                    Button("恢復預設清單") { settings.appTones = Settings.defaultAppTones }
                }
            }
            wordsSection
            Section("記錄") {
                LabeledContent("聽寫記錄檔（只存在本機）") {
                    Button("在 Finder 顯示") { NSWorkspace.shared.activateFileViewerSelecting([History.shared.url]) }
                }
                LabeledContent("詳細記錄（舊版留下的檔案含你說過的內容，不要傳給別人）") {
                    Button("在 Finder 顯示") { NSWorkspace.shared.activateFileViewerSelecting([Log.fileURL]) }
                }
            }
            Section("更新") {
                Toggle("自動檢查更新（只向 GitHub 查最新版本號，不送任何資料）", isOn: $settings.autoCheckUpdates)
                Text("目前版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "開發版")；更新檔來自 github.com/\(Updater.repo) 的 Release，安裝前會核對 sha256 與簽章。").font(.system(size: 12))
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: height)
    }

    private func appURL(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    /// nil hides a default for an app that is not installed. Whatever the user added or changed always shows.
    private func shownName(_ rule: AppToneRule) -> String? {
        if let url = appURL(rule.bundleId) { return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
        if Settings.defaultAppTones.contains(where: { $0.bundleId == rule.bundleId && $0.tone == rule.tone }), !rule.bundleId.hasSuffix(".") { return nil }
        return rule.bundleId
    }

    @ViewBuilder private func icon(_ id: String) -> some View {
        if let url = appURL(id) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16).accessibilityHidden(true) }
        else { Image(systemName: "app.dashed").frame(width: 16, height: 16).foregroundStyle(.secondary).accessibilityHidden(true) }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(_ words: MyWords, openWords: @escaping (MyWordsModel.Tab) -> Void) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(words, openWords: openWords)))
            w.title = "Hear Me 設定"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
