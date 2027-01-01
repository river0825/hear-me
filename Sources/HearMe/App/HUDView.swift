import SwiftUI

struct HUDView: View {
    var content: HUDContent
    var place: HUDPlacement
    /// The pointer rests on the small form: its right side becomes the close button.
    var closeShown = false
    var onAction: (HUDAction) -> Void = { _ in }
    var onClose: () -> Void = {}
    /// Where the button and the close button are, for the UI test. Origin top left.
    var onFrame: (String, CGRect) -> Void = { _, _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var onNotch: Bool { place.look == .notch }

    var body: some View {
        Group {
            switch place.layout {
            case .card: card
            case .aroundNotch: aroundNotch
            case .besideNotch: beside.frame(height: place.frame.height)
            case .row: row
            }
        }
        .background(background)
        .environment(\.colorScheme, onNotch ? .dark : scheme)
    }

    // MARK: listening and polishing

    private var beside: some View {
        HStack(spacing: 0) {
            icon(15).frame(width: HUDPlacement.side)
            Spacer(minLength: 0)
            trailing.frame(width: HUDPlacement.side)
        }
        .frame(width: place.frame.width, height: place.safeTop)
    }

    private var aroundNotch: some View {
        VStack(spacing: 0) {
            beside.padding(.bottom, place.barHeight - place.safeTop)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) { line; hint }.frame(height: HUDPlacement.line)
                if place.lines > 1 { secondLine.frame(height: HUDPlacement.secondLine, alignment: .top) }
            }
            .padding(.horizontal, 14)
        }
        .frame(width: place.frame.width, height: place.frame.height, alignment: .top)
    }

    private var row: some View {
        let first = onNotch ? HUDPlacement.line : place.lines > 1 ? 26 : place.frame.height
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) { icon(13).frame(width: 16); line; hint; trailing.frame(width: 24) }.frame(height: first)
            if place.lines > 1 { secondLine.padding(.leading, 24).frame(height: 16, alignment: .top) }
        }
        .padding(.horizontal, 9)
        .frame(width: place.frame.width, height: place.frame.height, alignment: .top)
    }

    private var line: some View {
        Text(content.title).font(.system(size: 12)).foregroundStyle(primary).lineLimit(1).truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var secondLine: some View { Text(content.detail).font(.system(size: 11)).foregroundStyle(secondary).lineLimit(1) }
    @ViewBuilder private var hint: some View {
        if let hint = content.hint { Text(hint).font(.system(size: 11)).foregroundStyle(secondary).fixedSize() }
    }

    @ViewBuilder private var trailing: some View {
        if closeShown { closeButton("取消這次聽寫", height: place.layout == .row ? place.frame.height : place.safeTop) } else {
            switch content.trailing {
            case .level: LevelBars(level: content.level, steady: reduceMotion).foregroundStyle(color(.red))
            case .busy:
                if reduceMotion { Text("…").foregroundStyle(color(.orange)) } else { Spinner().foregroundStyle(color(.orange)) }
            case .none: EmptyView()
            }
        }
    }

    // MARK: results

    private var card: some View {
        HStack(alignment: isStrip && !isList ? .center : .top, spacing: 10) {
            icon(16).frame(width: 20, height: isStrip ? 24 : 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 8) {
                    Text(content.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(primary).lineLimit(isStrip ? 1 : 2)
                        .frame(maxWidth: .infinity, minHeight: isStrip ? 24 : 18, alignment: .leading)
                    if buttonInTitle { button.padding(.vertical, isStrip ? 0 : -3) }
                    if isStrip, content.hasRedo { redoButton }
                }
                if !content.detail.isEmpty { small(content.detail, lines: content.detailLines) }
                ForEach(Array(content.rows.enumerated()), id: \.offset) { small($0.element, lines: 1) }
                if let extra = content.extra { small(extra, lines: content.choices.isEmpty ? 2 : 5).padding(.top, content.choices.isEmpty ? (content.rows.isEmpty ? 0 : 3) : 5) }
                ForEach(content.words) { wordLine($0) }
                if let more = content.moreWords { moreLine(more) }
                if !content.choices.isEmpty { choices.padding(.top, 8) }
                if content.action != nil, !buttonInTitle { button.padding(.top, 6) }
                if !isStrip, content.hasRedo { redoButton.padding(.top, 6) }
            }
            closeButton("關閉", height: 24).padding(.vertical, isStrip ? 0 : -3).padding(.trailing, -4)
        }
        .padding(.horizontal, 14).padding(.vertical, isStrip ? 8 : 12)
        .frame(width: !isStrip ? HUDPlacement.cardWidth : content.hasRedo || isList ? HUDPlacement.wideStrip.width : HUDPlacement.stripSize.width, alignment: .leading)
        .frame(maxHeight: HUDPlacement.maxCard)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        // 還是要貼上 is the only way back to the words: a click that just misses it must not close the card.
        .onTapGesture { if !content.staysOnClick { onClose() } }
        .disabled(content.isBusy)
    }

    // MARK: the user's words

    private func wordLine(_ w: HUDContent.Word) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(w.text).font(.system(size: 12)).foregroundStyle(primary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).help(w.text)
            if let b = w.button { wordButton(b, w.label, "word:\(w.id)") }
        }
        .padding(.top, 2)
    }

    private func moreLine(_ text: String) -> some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 12)).foregroundStyle(secondary).lineLimit(2).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            if content.hasMoreMenu { wordButton(.moreWords, text, "more") }
        }
        .padding(.top, 2)
    }

    private func wordButton(_ action: HUDAction, _ label: String, _ frame: String) -> some View {
        Button { onAction(action) } label: {
            face {
                HStack(spacing: 5) {
                    Text(action.label)
                    if action == .moreWords { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(secondary) }
                }
            }
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityHint(action == .moreWords ? "打開選單" : "")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame(frame, $0) }
        .fixedSize()
    }

    private var choices: some View {
        HStack(spacing: 8) {
            ForEach(Array(content.choices.enumerated()), id: \.offset) { i, c in
                Button { onAction(c) } label: { face { Text(c.label) } }.buttonStyle(.plain)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame("choice\(i)", $0) }
            }
        }
        .fixedSize()
    }

    /// 改這句 belongs to the text that was pasted; the others answer the message above them.
    private var buttonInTitle: Bool { content.action == .fix && content.symbol == "checkmark.circle.fill" || content.action == .revert || content.action == .restore }
    private var isStrip: Bool {
        switch content.form {
        case .strip, .list: return true
        default: return false
        }
    }
    private var isList: Bool { if case .list = content.form { return true } else { return false } }

    @ViewBuilder private var button: some View {
        if let action = content.action {
            HStack(spacing: 6) {
                // Beside the other button there is no room for the keys; they are in the menu bar and in the tooltip.
                if buttonInTitle, !(isStrip && content.hasRedo), let keys = content.fixKeys { Text(keys).font(.system(size: 11)).foregroundStyle(secondary) }
                Button { onAction(action) } label: { face { Text(action.label) } }
                    .buttonStyle(.plain)
                    .help(action == .restore ? "還原成第一次貼上的文字" : action == .fix ? "改這句的字\(content.fixKeys.map { "（\($0)）" } ?? "")" : "")
                    .accessibilityLabel(action == .restore ? "還原成第一次貼上的文字" : action.label)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame("action", $0) }
            }
            .fixedSize()
            .background(nearMiss)
        }
    }

    private var redoButton: some View {
        Button { onAction(.redo) } label: {
            face {
                HStack(spacing: 5) {
                    Text(HUDAction.redo.label)
                    if let keys = content.redoKeys { Text(keys).font(.system(size: 11)).foregroundStyle(secondary) }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(secondary)
                }
            }
        }
        .buttonStyle(.plain).help("換成別的語言或語氣").accessibilityLabel("翻譯或換語氣").accessibilityHint("打開選單")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame("redo", $0) }
        .fixedSize()
        .background(nearMiss)
    }

    private func face(_ label: () -> some View) -> some View {
        label().font(.system(size: 12, weight: .medium)).foregroundStyle(primary)
            .padding(.horizontal, isStrip && content.hasRedo ? 8 : 10).frame(height: 24)
            .background(primary.opacity(onNotch || scheme == .dark ? 0.18 : 0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
    }

    /// A click that just misses a button must not close the HUD.
    private var nearMiss: some View { Color.clear.contentShape(Rectangle()).padding(-8).onTapGesture {} }

    private func small(_ s: String, lines: Int) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(secondary).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: parts

    private func closeButton(_ label: String, height: CGFloat) -> some View {
        Button(action: onClose) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(primary)
                .frame(minWidth: 24, maxWidth: place.layout == .card ? 24 : .infinity).frame(height: height).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame("close", $0) }
    }

    private func icon(_ size: CGFloat) -> some View {
        Image(systemName: content.symbol).font(.system(size: size)).foregroundStyle(color(content.tint)).accessibilityHidden(true)
    }

    // MARK: colours

    private var isDark: Bool { onNotch || scheme == .dark }
    private var primary: Color { onNotch ? .white : Color(nsColor: .labelColor) }
    private var secondary: Color {
        if contrast == .increased { return primary }
        return onNotch ? .white.opacity(0.78) : isDark ? Color(hex: 0xD2D2D7) : Color(hex: 0x3C3C43)
    }
    private func color(_ t: HUDContent.Tint) -> Color {
        switch t {
        case .red: return isDark ? Color(hex: 0xFF453A) : Color(hex: 0xD70015)
        case .orange: return isDark ? Color(hex: 0xFF9F0A) : Color(hex: 0xB25000)
        case .green: return isDark ? Color(hex: 0x32D74B) : Color(hex: 0x1A7F37)
        case .gray: return isDark ? Color(hex: 0xC7C7CC) : Color(hex: 0x5B5B60)
        }
    }

    @ViewBuilder private var background: some View {
        let strong = contrast == .increased
        if onNotch {
            let isCard = place.layout != .aroundNotch && place.layout != .besideNotch
            let shape = UnevenRoundedRectangle(topLeadingRadius: isCard ? 12 : 0, bottomLeadingRadius: isCard ? 18 : 14,
                                               bottomTrailingRadius: isCard ? 18 : 14, topTrailingRadius: isCard ? 12 : 0, style: .continuous)
            shape.fill(.black).overlay {
                if isCard {
                    // Open where the neck comes in, or a line would cut the card off from the notch.
                    shape.strokeBorder(.white.opacity(strong ? 0.7 : 0.22)).mask {
                        VStack(spacing: 0) {
                            HStack(spacing: 0) { Rectangle(); Color.clear.frame(width: place.notchWidth + NotchNeck.fillet * 2); Rectangle() }.frame(height: 1)
                            Rectangle()
                        }
                    }
                }
            }
        } else {
            let shape = RoundedRectangle(cornerRadius: place.layout == .row ? 13 : 14, style: .continuous)
            Group {
                if strong || reduceTransparency { shape.fill(Color(nsColor: .windowBackgroundColor)) } else { shape.fill(.regularMaterial) }
            }
            .overlay(shape.strokeBorder(Color(nsColor: strong ? .labelColor : .separatorColor)))
        }
    }
}

/// The black piece between the notch and a card, with hollow corners where it meets the card.
struct NotchNeck: Shape {
    static let fillet: CGFloat = 8
    func path(in r: CGRect) -> Path {
        let f = Self.fillet
        var p = Path()
        p.move(to: CGPoint(x: r.minX + f, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - f, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - f, y: r.maxY - f))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.maxX - f, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + f, y: r.maxY - f), control: CGPoint(x: r.minX + f, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The measured loudness; it stands still when the microphone hears nothing.
private struct LevelBars: View {
    var level: Float
    var steady: Bool
    var body: some View {
        if steady { Circle().frame(width: 7, height: 7).opacity(level > 0.15 ? 1 : 0.35) } else {
            HStack(spacing: 2) {
                ForEach(Array([0.55, 1, 0.75, 0.45].enumerated()), id: \.offset) { _, share in
                    Capsule().frame(width: 2.5, height: 3 + 11 * CGFloat(level) * share)
                }
            }
            .frame(height: 14).animation(.linear(duration: 0.08), value: level)
        }
    }
}

private struct Spinner: View {
    @State private var on = false
    var body: some View {
        Circle().trim(from: 0, to: 0.7).stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 12, height: 12)
            .rotationEffect(.degrees(on ? 360 : 0)).animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: on)
            .onAppear { on = true }
    }
}

private extension Color {
    init(hex: Int) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}
