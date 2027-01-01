import AppKit
import SwiftUI

/// What the window 我的詞 is showing. Apart from the view, so that it can be drawn and tested in any state.
@MainActor
final class MyWordsModel: ObservableObject {
    enum Tab { case known, asked }
    enum Field: Hashable { case search, list, add, addHeard, edit, answer(UUID), choice(UUID) }

    let words: MyWords
    @Published var tab = Tab.known { didSet { if tab != oldValue { editing = nil } } }
    @Published var search = ""
    @Published var selected: String?
    /// The word whose row is open, and what is typed there.
    @Published var editing: String?
    @Published var editText = ""
    @Published var newWord = ""
    @Published var newHeard = ""
    @Published var answers: [UUID: String] = [:]
    @Published var showsCounting = false
    @Published var clearing: MyWords.Clear?
    @Published private(set) var result: MyWords.Result?
    /// Where the keyboard should go next.
    @Published var focus: Field?
    weak var undoManager: UndoManager?

    init(words: MyWords) { self.words = words }

    var rows: [MyWords.Row] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return words.rows }
        return words.rows.filter { r in ([r.text] + r.heard.map(\.wrong)).contains { $0.localizedCaseInsensitiveContains(q) } }
    }
    var automatic: Int { words.rows.count { !$0.isYours } }
    /// What 清除 would take away: a word of the user's own that was stopped stays.
    var waiting: Int { words.learned.pending.count { !$0.isYours } }
    var isEmpty: Bool { words.rows.isEmpty && words.learned.pending.isEmpty }

    @discardableResult
    func say(_ r: MyWords.Result) -> Bool {
        result = r
        announce(MyWordsText.message(r))
        undoManager?.removeAllActions(withTarget: self)
        // What was typed in a field comes first otherwise, and ⌘Z would only bring that back.
        if r.canUndo { undoManager?.removeAllActions(); undoManager?.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.undo() } } }
        return !r.isProblem
    }

    func undo() {
        guard words.canUndo else { return }
        let before = Set(words.rows.map(\.text)), was = result
        say(words.undo())
        if case .added = was { focus = .add; return }
        if case .addedMany = was { focus = .add; return }
        if case .addedButReplaced = was { focus = .add; return }
        selected = words.rows.first { !before.contains($0.text) }?.text ?? selected
        focus = tab == .known ? .list : words.toConfirm.first?.first.map { .choice($0.id) }
    }

    func add() {
        guard say(words.add(newWord, heard: newHeard)) else { focus = newWord.isEmpty ? .add : isAboutHeard ? .addHeard : .add; return }
        // A search would hide what was just added.
        let word = MyWords.split(newWord).first
        (newWord, newHeard, focus, search) = ("", "", .add, "")
        if words.rows.contains(where: { $0.text == word }) { selected = word }
    }
    private var isAboutHeard: Bool {
        if case .tooShort(let w) = result { return w == newHeard.trimmingCharacters(in: .whitespacesAndNewlines) }
        return result == .same
    }

    func edit(_ r: MyWords.Row) { (selected, editing, editText, focus) = (r.text, r.text, r.text, .edit) }
    func stopEditing() { (editing, focus) = (nil, .list) }
    func save(_ r: MyWords.Row) {
        let text = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == r.text { return stopEditing() }
        guard say(words.rename(r, to: text)) else { focus = .edit; return }
        (selected, editing, focus) = (text, nil, .list)
    }

    func delete(_ r: MyWords.Row) {
        let list = rows, i = list.firstIndex { $0.id == r.id } ?? 0
        guard say(words.delete(r)) else { return }
        editing = nil
        selected = i + 1 < list.count ? list[i + 1].id : i > 0 ? list[i - 1].id : nil
        focus = list.count > 1 ? .list : .add
    }

    func dropHeard(_ c: Correction) { say(words.dropHeard(c)); focus = .edit }
    func dropKept(_ h: String, _ r: MyWords.Row) { say(words.dropKept(h, of: r.text)); focus = .edit }
    func neverAgain(_ r: MyWords.Row) { say(words.neverAgain(r)); focus = .edit }

    private func afterAnswer(_ i: Int) {
        let left = words.toConfirm
        focus = left.isEmpty ? nil : .choice(left[min(i, left.count - 1)][0].id)
    }
    func answer(_ g: [LearnedWord], _ text: String) {
        let i = words.toConfirm.firstIndex { $0[0].id == g[0].id } ?? 0
        guard say(words.confirm(g, as: text)) else { focus = .answer(g[0].id); return }
        answers[g[0].id] = nil
        afterAnswer(i)
    }
    func dismiss(_ g: [LearnedWord]) {
        let i = words.toConfirm.firstIndex { $0[0].id == g[0].id } ?? 0
        if say(words.dismiss(g)) { afterAnswer(i) }
    }
    func clear() {
        guard let what = clearing else { return }
        clearing = nil
        say(words.clear(what))
    }

    func closed() {
        (result, editing, search) = (nil, nil, "")
        undoManager?.removeAllActions(withTarget: self)
        words.forgetUndo()
    }
}

/// 我的詞: look at, add, change and delete the user's words, and answer what Hear Me is not sure about.
struct MyWordsView: View {
    @ObservedObject var model: MyWordsModel
    @ObservedObject var words: MyWords
    @ObservedObject var settings: Settings
    @FocusState private var focus: MyWordsModel.Field?
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: MyWordsModel) { (self.model, words, settings) = (model, model.words, model.words.settings) }

    /// `.secondary` is too light for 12 pt.
    private var dim: Color {
        contrast == .increased ? .primary : scheme == .dark ? Color(red: 0.82, green: 0.82, blue: 0.84) : Color(red: 0.235, green: 0.235, blue: 0.263)
    }
    private func small(_ s: String) -> some View { Small(text: s, color: dim) }

    private struct Small: View {
        let text: String, color: Color
        @Environment(\.backgroundProminence) private var prominence
        var body: some View {
            // On the blue of a selected row only the system's own colour can be read.
            Text(text).font(.system(size: 12)).foregroundStyle(prominence == .increased ? .primary : color).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if words.isBroken { broken } else {
                top
                if !settings.learnsWords { off }
                if model.tab == .known { known } else { asked }
                if model.tab == .known { adding }
                bottom
            }
        }
        .padding(16)
        .frame(width: 520).frame(minHeight: 420, maxHeight: .infinity)
        .background {
            Button("") { model.tab = .known; focus = .search }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
            // An empty field keeps ⌘Z to itself and does nothing with it.
            Button("") { model.undo() }.keyboardShortcut("z").opacity(0).accessibilityHidden(true)
                .disabled(!words.canUndo || model.editing != nil || !(model.newWord + model.newHeard + model.search).isEmpty || model.answers.values.contains { !$0.isEmpty })
        }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, new in model.undoManager = new }
        .onChange(of: model.focus) { _, new in if let new { DispatchQueue.main.async { focus = new; model.focus = nil } } }
        .alert(clearTitle, isPresented: Binding(get: { model.clearing != nil }, set: { if !$0 { model.clearing = nil } })) {
            Button("取消", role: .cancel) {}.keyboardShortcut(.defaultAction)
            Button(model.clearing == .all ? "全部清除" : "清除", role: .destructive) { model.clear() }
        } message: { Text(clearDetail) }
    }

    // MARK: around the list

    private var top: some View {
        HStack {
            Picker("", selection: $model.tab) {
                Text("已記住" + count(words.rows.count)).tag(MyWordsModel.Tab.known)
                Text("待確認" + count(words.toConfirm.count)).tag(MyWordsModel.Tab.asked)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("要看的詞")
            Spacer()
            if model.tab == .known, words.rows.count > 1 {
                TextField("搜尋", text: $model.search).textFieldStyle(.roundedBorder).frame(width: 170)
                    .focused($focus, equals: .search).accessibilityLabel("搜尋已記住的詞")
                    .onExitCommand { model.search = ""; focus = .list }
            }
        }
    }
    private func count(_ n: Int) -> String { n == 0 ? "" : " \(n)" }

    private var off: some View {
        HStack(alignment: .firstTextBaseline) {
            small("自動記住關著：不會自動記新的，標「先不用」的也不會換。其他的照常。")
            Spacer()
            Button("打開") { settings.learnsWords = true; settings.sawWordsNews() }.accessibilityLabel("打開自動記住")
        }
        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func empty(_ title: String, _ detail: String = "") -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if !detail.isEmpty { small(detail).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: 380).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var broken: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("讀不到「我的詞」").font(.system(size: 13, weight: .semibold))
            small("檔案可能壞了。Hear Me 沒有動它，聽寫照常能用。")
            if let url = words.brokenFile { Button("在 Finder 顯示") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var adding: some View {
        HStack(spacing: 8) {
            // A list from elsewhere comes with line breaks, and a text field would drop them.
            TextField("正確的寫法", text: $model.newWord).focused($focus, equals: .add).onSubmit(model.add)
                .onChange(of: model.newWord) { _, new in
                    if new.contains(where: \.isNewline) { model.newWord = MyWords.split(new).joined(separator: "、") }
                }
            TextField("常被聽成（可不填）", text: $model.newHeard).focused($focus, equals: .addHeard).onSubmit(model.add)
            Button("加入", action: model.add).disabled(model.newWord.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .textFieldStyle(.roundedBorder)
    }

    private var hint: String {
        if model.tab == .asked { return "30 天沒再說到的會自己拿掉。" }
        return model.newHeard.isEmpty ? "聽到同音的字，會看前後文換成這些寫法；沒把握就不換。" : "聽到「常被聽成」那個寫法，一定會換。"
    }

    private var bottom: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            small(model.result.map(MyWordsText.message) ?? hint)
            if words.canUndo, model.result?.canUndo == true { Button("復原") { model.undo() } }
            Spacer()
            if !model.isEmpty {
                Menu("清除") {
                    if model.waiting > 0 { Button("待確認和還在計次的 \(model.waiting) 個…") { model.clearing = .pending } }
                    if model.automatic > 0 { Button("自動記住的 \(model.automatic) 個…") { model.clearing = .automatic } }
                    Button("全部清除…") { model.clearing = .all }
                }
                .fixedSize()
            }
        }
        .frame(minHeight: 24)
    }

    private var clearTitle: String {
        switch model.clearing {
        case .pending: return "清除待確認和還在計次的 \(model.waiting) 個詞？"
        case .automatic: return "清除自動記住的 \(model.automatic) 個詞？"
        default: return words.rows.isEmpty ? "全部清除？" : "清除全部 \(words.rows.count) 個詞？"
        }
    }
    private var clearDetail: String {
        switch model.clearing {
        case .pending: return "不能復原。以後再說到，可能會再問你。"
        case .automatic: return "不能復原。你加的、改過的和確認過的會留著。"
        default:
            let n = words.learned.pending.count
            return "包括你自己加的" + (n > 0 ? "，還有待確認和還在計次的 \(n) 個" : "") + "。以前刪掉的詞也可能再被記住。不能復原。"
        }
    }

    // MARK: 已記住

    @ViewBuilder private var known: some View {
        if words.rows.isEmpty {
            empty("還沒有詞", "貼上後按「改這句」改過的詞會出現在這裡。" + (settings.learnsWords && settings.readsBack ? "直接在文字裡同樣改兩次的也會。" : "") + "也可以現在就在下面加人名或產品名。")
        } else if model.rows.isEmpty {
            empty("找不到「\(model.search)」")
        } else {
            List(selection: $model.selected) { ForEach(model.rows) { row($0).tag($0.id) } }
                .listStyle(.bordered)
                .focused($focus, equals: .list)
                .onKeyPress(.return) { act { model.edit($0) } }
                .onDeleteCommand { _ = act { model.delete($0) } }
        }
    }

    private func act(_ body: (MyWords.Row) -> Void) -> KeyPress.Result {
        // Not `focus == .list`: that stays nil when the keyboard comes back from a row that was open.
        guard model.editing == nil, let r = model.rows.first(where: { $0.id == model.selected }) else { return .ignored }
        body(r)
        return .handled
    }

    private func icon(_ name: String, _ help: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(help).accessibilityLabel(label)
    }

    @ViewBuilder private func row(_ r: MyWords.Row) -> some View {
        if model.editing == r.id { editor(r) } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    small(MyWordsText.detail(r, isOff: !settings.learnsWords))
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(r.text).accessibilityValue(MyWordsText.detail(r, isOff: !settings.learnsWords))
                Spacer()
                icon("pencil", "修改", "修改 \(r.text)") { model.edit(r) }
                icon("minus.circle", "刪除", "刪除 \(r.text)") { model.delete(r) }
            }
            .frame(minHeight: 46)
        }
    }

    private func editor(_ r: MyWords.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("正確的寫法", text: $model.editText).textFieldStyle(.roundedBorder).focused($focus, equals: .edit)
                    .onSubmit { model.save(r) }.onExitCommand { model.stopEditing() }
                Button("取消") { model.stopEditing() }
                Button("儲存") { model.save(r) }.buttonStyle(.borderedProminent)
            }
            ForEach(r.heard) { c in
                piece("聽到「\(c.wrong)」就換", "聽到「\(c.wrong)」不一定要換") { model.dropHeard(c) }
            }
            ForEach(r.word?.keep ?? [], id: \.self) { h in
                piece("你改回過，聽到「\(h)」不換", "聽到「\(h)」又可以換") { model.dropKept(h, r) }
            }
            if let h = words.lastHeard[r.text] {
                HStack { small("剛才把「\(h)」換成它"); Button("以後不要換") { model.neverAgain(r) }.controlSize(.small) }
            }
            if let c = r.word.flatMap(MyWordsText.context) { small(c) }
        }
        .padding(.vertical, 8)
    }

    private func piece(_ text: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 2) { small(text); icon("minus.circle", label, label, action) }
    }

    // MARK: 待確認

    @ViewBuilder private var asked: some View {
        let groups = words.toConfirm, counting = words.counting
        if !groups.isEmpty { small("Hear Me 不確定這些詞怎麼寫。點對的寫法，以後就照它寫；不理它也沒關係，不會自己用。") }
        if groups.isEmpty, counting.isEmpty { empty("沒有要確認的", "你常說、但不確定怎麼寫的詞，會列在這裡問你。") } else {
            if groups.isEmpty { empty("沒有要確認的", "你常說、但不確定怎麼寫的詞，會列在這裡問你。").frame(maxHeight: 90) }
            List {
                ForEach(groups, id: \.[0].id) { question($0) }
                if !counting.isEmpty {
                    // Not a DisclosureGroup: in a list with a border its arrow lies on the words.
                    Button { model.showsCounting.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.showsCounting ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 12)
                            Text("還在計次的 \(counting.count) 個詞").font(.system(size: 13))
                            Spacer()
                        }
                        .frame(minHeight: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(model.showsCounting ? "已展開" : "已收合")
                    if model.showsCounting {
                        small("說得夠多次才會問你。現在不會用到。")
                        ForEach(counting) { w in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) { Text(w.text).font(.system(size: 13)); small(MyWordsText.detail(asked: [w])) }
                                    .accessibilityElement(children: .combine)
                                Spacer()
                                Button("不要記") { model.dismiss([w]) }.help("以後不會再問這個詞").accessibilityLabel("不要記「\(w.text)」")
                            }
                            .frame(minHeight: 40)
                        }
                    }
                }
            }
            .listStyle(.bordered)
        }
    }

    private func question(_ g: [LearnedWord]) -> some View {
        let id = g[0].id, typed = Binding(get: { model.answers[id] ?? "" }, set: { model.answers[id] = $0 })
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                let choices = Array(g.prefix(3).enumerated())
                ViewThatFits(in: .horizontal) {
                    HStack { ForEach(choices, id: \.element.id) { choice($0.element, $0.offset, g) } }
                    VStack(alignment: .leading) { ForEach(choices, id: \.element.id) { choice($0.element, $0.offset, g) } }
                }
                Spacer()
                Button("不要記") { model.dismiss(g) }.help("以後不會再問這個詞").accessibilityLabel("不要記「\(g[0].text)」")
            }
            HStack {
                TextField(g.count > 1 ? "都不對？打正確的寫法" : "不對？打正確的寫法", text: typed).textFieldStyle(.roundedBorder).frame(width: 220)
                    .focused($focus, equals: .answer(id)).onSubmit { model.answer(g, typed.wrappedValue) }
                    .accessibilityLabel("都不對的話，打正確的寫法")
                if !typed.wrappedValue.isEmpty { Button("記住") { model.answer(g, typed.wrappedValue) } }
            }
            small(MyWordsText.detail(asked: g)).help(g.compactMap(MyWordsText.context).joined(separator: "\n"))
        }
        .padding(.vertical, 8)
    }

    private func choice(_ w: LearnedWord, _ i: Int, _ g: [LearnedWord]) -> some View {
        Button((w.isStopped == true ? "繼續用" : "用") + "「\(w.text)」") { model.answer(g, w.text) }
            .focused($focus, equals: .choice(w.id))
            .accessibilityHint("第 \(i + 1) 種寫法，說過 \(w.count) 次。要聽每個字，用逐字朗讀。")
    }
}

@MainActor
final class MyWordsWindowController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private(set) var model: MyWordsModel?

    /// `tab` only when the window was closed: nobody wants to be moved while looking.
    func show(_ words: MyWords, tab: MyWordsModel.Tab, always: Bool = false) {
        if window == nil {
            let m = MyWordsModel(words: words)
            let w = NSWindow(contentViewController: NSHostingController(rootView: MyWordsView(model: m)))
            w.title = "我的詞"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.contentMinSize = NSSize(width: 520, height: 420)
            w.contentMaxSize = NSSize(width: 520, height: 10_000)
            w.setContentSize(NSSize(width: 520, height: 530))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            (window, model) = (w, m)
        }
        if always || window?.isVisible != true { model?.tab = tab }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { model?.closed() }
}
