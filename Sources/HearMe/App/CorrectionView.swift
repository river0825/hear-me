import AppKit
import SwiftUI

/// "已記住的更正": look at, add or delete what Hear Me learned.
struct CorrectionView: View {
    @ObservedObject var store: CorrectionStore
    @State private var wrong = ""
    @State private var right = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.items.isEmpty {
                Text("還沒有。貼上後按「改這句」，改過的字會出現在這裡。")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.items.sorted { $0.date > $1.date }) { c in
                        HStack {
                            Text(c.wrong)
                            Text("→").foregroundStyle(.secondary)
                            Text(c.right)
                            Spacer()
                            Button(role: .destructive) { store.remove(id: c.id) } label: {
                                Image(systemName: "minus.circle").frame(width: 24, height: 24).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("刪除更正 \(c.wrong) → \(c.right)")
                            .help("刪除")
                        }
                    }
                }
            }
            HStack {
                TextField("聽錯的寫法", text: $wrong)
                Text("→")
                TextField("正確的寫法", text: $right).onSubmit(save)
                Button("新增") { save() }.disabled(wrong.isEmpty || right.isEmpty)
            }
            Text(message.isEmpty ? "中文至少 2 個字、英文至少 3 個字母，太短會誤改別的地方。" : message)
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 480, height: 420)
    }

    private func save() {
        guard !wrong.isEmpty, !right.isEmpty else { return }
        if store.learn(wrong: wrong, right: right) {
            message = "記住了：\(wrong) → \(right)"
            wrong = ""; right = ""
        } else {
            message = "「\(wrong)」太短，或跟正確的寫法一樣，沒有記住。"
        }
    }
}

@MainActor
final class CorrectionWindowController {
    private var window: NSWindow?

    func show(store: CorrectionStore) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: CorrectionView(store: store)))
            w.title = "已記住的更正"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
