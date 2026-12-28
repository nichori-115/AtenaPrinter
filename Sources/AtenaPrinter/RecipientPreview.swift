import SwiftUI

struct PreviewPaperBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        scheme == .dark ? Color(white: 0.14) : Color(red: 0.94, green: 0.93, blue: 0.91)
    }
}

/// The one postcard preview, shared by all tabs.
struct PostcardPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    var body: some View {
        if ui.step == .recipients && store.recipients.isEmpty {
            EmptyRecipients(ui: ui)
        } else if ui.step == .recipients && ui.visibleIDs.isEmpty {
            ContentUnavailableView {
                Label("該当する宛先がありません", systemImage: "magnifyingglass")
            } actions: {
                Button("絞り込みを解除") { ui.search = ""; ui.filter = .all }
            }
        } else if ui.step == .print && store.recipients.isEmpty {
            ContentUnavailableView("印刷する宛先がありません", systemImage: "printer")
        } else {
            let person = ui.current(in: store) ?? .sample
            VStack(spacing: 0) {
                header(person).padding(.horizontal, 20).frame(height: 42)
                if ui.grid {
                    PrintGrid(targets: list, ui: ui)
                } else {
                    card(person)
                }
                footer(person).padding(.horizontal, 20).frame(height: 46)
            }
        }
    }

    /// The people the arrows step through.
    private var list: [Recipient] {
        switch ui.step {
        case .recipients:
            let visible = Set(ui.visibleIDs)
            return store.recipients.filter { visible.contains($0.id) }
        case .sender: return store.recipients
        case .print: return ui.printTargets(in: store)
        }
    }

    private func sender(for person: Recipient) -> Sender {
        ui.step == .sender ? store.senderBinding(ui.editingSenderID).wrappedValue : store.sender(for: person)
    }

    private func header(_ person: Recipient) -> some View {
        HStack {
            if ui.grid {
                Text("一覧").font(.headline)
                Spacer()
            } else {
                Text(person.displayName).font(.headline).lineLimit(1)
                Spacer()
                if let problem = person.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize()
                } else if let warning = Postcard.addressWarning(person, settings: store.settings) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize()
                        .help("年賀はがきの印刷部分に重ならないよう、住所の文字を小さくしています。住所を短くできないか確認してください。")
                }
                if let reason = exclusion(person) {
                    Text(reason).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
    }

    private func exclusion(_ person: Recipient) -> String? {
        if person.isMourning { return "喪中・印刷対象外" }
        if !person.isSending { return "送らない・印刷対象外" }
        if ui.step == .print && ui.selectionOnly && !ui.selection.contains(person.id) { return "選択外・印刷対象外" }
        return nil
    }

    private func card(_ person: Recipient) -> some View {
        GeometryReader { geometry in
            let aspect = Postcard.widthMM / Postcard.heightMM
            let fit = min(geometry.size.width - 48, (geometry.size.height - 36) * aspect)
            let width = max(1, fit) * ui.zoom
            ScrollView([.horizontal, .vertical]) {
                PostcardView(recipient: person, sender: sender(for: person), settings: store.settings)
                    .frame(width: width, height: width / aspect)
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .padding(.vertical, 18).padding(.horizontal, 24)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
            }
            .defaultScrollAnchor(.center)
        }
    }

    private func footer(_ person: Recipient) -> some View {
        HStack(spacing: 12) {
            if ui.grid {
                Text("\(list.count)枚")
            } else if ui.step == .recipients && ui.selection.count > 1 {
                Text("\(ui.selection.count)件を選択中")
            } else {
                let position = list.firstIndex { $0.id == person.id }.map { "\($0 + 1)" } ?? "–"
                arrow("前の宛先", "chevron.left", .leftArrow, to: list.neighbor(of: person.id, step: -1, in: store.recipients))
                Text("\(position) / \(list.count)").monospacedDigit()
                arrow("次の宛先", "chevron.right", .rightArrow, to: list.neighbor(of: person.id, step: 1, in: store.recipients))
            }
            Spacer()
            if ui.step == .print {
                Button(ui.grid ? "1枚表示" : "一覧", systemImage: ui.grid ? "rectangle.portrait" : "square.grid.2x2") { ui.grid.toggle() }
                    .labelStyle(.titleAndIcon).disabled(list.isEmpty && !ui.grid)
            }
            if !ui.grid {
                Button("縮小", systemImage: "minus.magnifyingglass") { ui.zoom -= 0.25 }.disabled(ui.zoom <= 0.5)
                Button("全体表示", systemImage: "arrow.up.left.and.arrow.down.right") { ui.zoom = 1 }
                    .labelStyle(.titleAndIcon).help("画面に合わせる")
                Button("拡大", systemImage: "plus.magnifyingglass") { ui.zoom += 0.25 }.disabled(ui.zoom >= 3)
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.plain)
    }

    private func arrow(_ title: String, _ symbol: String, _ key: KeyEquivalent, to target: Recipient?) -> some View {
        Button(title, systemImage: symbol) {
            guard let target else { return }
            ui.currentID = target.id
            if ui.step == .recipients { ui.selection = [target.id] }
        }
        .disabled(target == nil)
        // ⌘← and ⌘→ move the text cursor while editing, so they turn cards only when printing.
        .keyboardShortcut(ui.step == .print ? KeyboardShortcut(key, modifiers: .command) : nil)
    }
}
