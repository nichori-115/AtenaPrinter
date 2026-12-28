import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RecipientsStep: View {
    @Environment(\.undoManager) private var undoManager
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState
    @FocusState private var field: RecipientEditor.Field?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let editing = field != nil && ui.selection.count == 1 ? ui.selection.first : nil
        let rows = ui.filter.rows(in: store.recipients, search: ui.search, editing: editing)
        let ids = rows.map(\.id)
        let selected = rows.filter { ui.selection.contains($0.id) }
        HSplitView {
            sidebar(rows: rows)
                .frame(minWidth: 250, idealWidth: 270, maxWidth: 310)
                .background(.regularMaterial)

            Group {
                if store.recipients.isEmpty {
                    EmptyRecipients(ui: ui)
                } else if let recipient = selected.first, let index = ids.firstIndex(of: recipient.id) {
                    RecipientPreview(ui: ui, recipient: recipient, ids: ids, index: index)
                } else if rows.isEmpty {
                    ContentUnavailableView {
                        Label("該当する宛先がありません", systemImage: "magnifyingglass")
                    } actions: {
                        Button("絞り込みを解除") { ui.search = ""; ui.filter = .all }
                    }
                } else {
                    ContentUnavailableView("宛先を選択", systemImage: "person.crop.rectangle")
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            .background(PreviewPaperBackground())

            if ui.showsEditor, let recipient = selected.first {
                if selected.count == 1 {
                    RecipientEditor(recipient: store.binding(recipient.id, \.self), field: $field, senders: store.senders,
                                    defaultSender: store.defaultSender) {
                        requestDelete([recipient.id], rows: rows)
                    }
                    .onSubmit { field = nil }
                    .id(recipient.id)
                    .frame(minWidth: 310, idealWidth: 330, maxWidth: 360)
                } else {
                    BatchEditor(selection: selected) {
                        requestDelete(Set(selected.map(\.id)), rows: rows)
                    }
                    .frame(minWidth: 310, idealWidth: 330, maxWidth: 360)
                }
            }
        }
        .onChange(of: ids, initial: true) {
            let remaining = ui.selection.intersection(ids)
            if remaining.isEmpty, let first = ids.first {
                ui.selection = [first]
            } else if remaining != ui.selection {
                ui.selection = remaining
            }
        }
        .alert(deleteAlertTitle, isPresented: Binding(
            get: { !ui.pendingDeleteIDs.isEmpty },
            set: { if !$0 { ui.pendingDeleteIDs = [] } }
        )) {
            Button("キャンセル", role: .cancel) { ui.pendingDeleteIDs = [] }
            Button("削除", role: .destructive) {
                let target = ui.pendingDeleteIDs
                ui.pendingDeleteIDs = []
                performDelete(target, rows: rows)
            }
        } message: {
            Text("削除後は ⌘Z で戻せます。")
        }
        .background {
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { ui.step = .print } label: {
                    Label("印刷対象 \(store.printTargets.count)枚", systemImage: "printer")
                        .labelStyle(.titleAndIcon).monospacedDigit()
                }
                .help("絞り込みに関係なく、今年送るすべての宛先を印刷画面で確認")
                Button { ui.showsEditor.toggle() } label: {
                    Label(ui.showsEditor ? "編集パネルを隠す" : "編集パネルを表示", systemImage: "sidebar.right")
                }
                .disabled(selected.isEmpty)
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
    }

    private func sidebar(rows: [Recipient]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { add() } label: { Label("宛先を追加", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Spacer()
                Menu {
                    Button("テキスト・画像…", systemImage: "text.viewfinder") { ui.showPaste = true }
                    Button("Macの連絡先…", systemImage: "person.crop.rectangle.stack") { ui.showContacts = true }
                    Button("CSV…", systemImage: "tablecells") { importCSV() }
                } label: { Label("取り込み", systemImage: "square.and.arrow.down") }
                Menu {
                    Button("CSVに書き出す…", systemImage: "square.and.arrow.up") { exportCSV() }
                    Divider()
                    Button("住所録を空にする…") { clearAddressBook() }
                        .disabled(store.recipients.isEmpty)
                    Divider()
                    Button("住所録の保存場所…") { ui.showStorage = true }
                    Button("保存場所をFinderで表示") { store.revealInFinder() }
                } label: { Label("住所録の管理", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                .menuIndicator(.hidden).help("住所録の管理")
                .fixedSize()
            }
            .buttonStyle(.borderless).padding(.horizontal, 16).padding(.top, 12)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    TextField("名前・住所・郵便番号", text: $ui.search)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    if !ui.search.isEmpty {
                        Button { ui.search = "" } label: {
                            Label("検索をクリア", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .padding(.bottom, 10)
                ForEach(RecipientFilter.allCases, id: \.self) { filter in
                    Button { field = nil; ui.filter = filter } label: {
                        HStack {
                            Image(systemName: filter.symbol).frame(width: 18).foregroundStyle(.tint)
                            Text(filter.rawValue)
                            Spacer()
                            Text("\(store.recipients.filter(filter.includes).count)")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.horizontal, 9).frame(height: 30).contentShape(Rectangle())
                        .background(.tint.opacity(ui.filter == filter ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(ui.filter == filter ? .isSelected : [])
                }
            }
            .padding(12)
            Divider()
            HStack {
                Text("宛先 \(rows.count)件 · 選択 \(ui.selection.count)件").font(.callout.bold()).foregroundStyle(.secondary)
                Spacer()
                Button("すべて選択") {
                    ui.selection = Set(rows.map(\.id))
                    ui.showsEditor = true
                }.disabled(rows.isEmpty)
            }
            .buttonStyle(.borderless).controlSize(.small).padding(.horizontal, 16).padding(.top, 12)
            ScrollViewReader { proxy in
                List(rows, selection: $ui.selection) { recipient in
                    RecipientRow(recipient: recipient, sending: store.binding(recipient.id, \.isSending))
                        .contextMenu { rowContextMenu(for: recipient, rows: rows) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                requestDelete([recipient.id], rows: rows)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                }
                .listStyle(.sidebar).scrollContentBackground(.hidden)
                .onDeleteCommand {
                    let selectedIDs = ui.selection.intersection(rows.map(\.id))
                    if !selectedIDs.isEmpty {
                        requestDelete(selectedIDs, rows: rows)
                    }
                }
                .onChange(of: ui.selection, initial: true) {
                    if ui.selection.count == 1, let id = ui.selection.first {
                        proxy.scrollTo(id)
                    } else if ui.selection.count > 1 {
                        ui.showsEditor = true
                    }
                }
            }
            Divider()
            HStack(spacing: 6) {
                Button { ui.showStorage = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.isCustomLocation ? "externaldrive" : "folder")
                            .foregroundStyle(.secondary)
                        Text("保存先: \(store.locationShortLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "gearshape")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(store.displayPath)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func rowContextMenu(for recipient: Recipient, rows: [Recipient]) -> some View {
        let targetIDs: Set<Recipient.ID> = ui.selection.contains(recipient.id) ? ui.selection.intersection(rows.map(\.id)) : [recipient.id]
        if targetIDs.count > 1 {
            Button("\(targetIDs.count)件を今年は送る") {
                RecipientBatchAction.send.apply(to: targetIDs, in: &store.recipients)
            }
            Button("\(targetIDs.count)件を今年は送らない") {
                RecipientBatchAction.skip.apply(to: targetIDs, in: &store.recipients)
            }
            Divider()
            Button("\(targetIDs.count)件を喪中にする") {
                RecipientBatchAction.markMourning.apply(to: targetIDs, in: &store.recipients)
            }
            Button("\(targetIDs.count)件の喪中を解除") {
                RecipientBatchAction.clearMourning.apply(to: targetIDs, in: &store.recipients)
            }
            if store.senders.count > 1 {
                Divider()
                Menu("\(targetIDs.count)件の差出人を変更") {
                    Button("いつもの (\(store.defaultSender.label))") {
                        applySender(nil, to: targetIDs)
                    }
                    ForEach(store.senders) { sender in
                        Button(sender.label.isEmpty ? "(名前なし)" : sender.label) {
                            applySender(sender.id, to: targetIDs)
                        }
                    }
                }
            }
            Divider()
            Button("\(targetIDs.count)件を削除…", role: .destructive) {
                requestDelete(targetIDs, rows: rows)
            }
        } else {
            if !recipient.isMourning {
                Button(recipient.isSending ? "今年は送らない" : "今年は送る") {
                    let action: RecipientBatchAction = recipient.isSending ? .skip : .send
                    action.apply(to: [recipient.id], in: &store.recipients)
                }
            }
            Button(recipient.isMourning ? "喪中を解除" : "喪中にする") {
                let action: RecipientBatchAction = recipient.isMourning ? .clearMourning : .markMourning
                action.apply(to: [recipient.id], in: &store.recipients)
            }
            if store.senders.count > 1 {
                Divider()
                Menu("差出人を変更") {
                    Button {
                        applySender(nil, to: [recipient.id])
                    } label: {
                        if recipient.senderID == nil {
                            Label("いつもの (\(store.defaultSender.label))", systemImage: "checkmark")
                        } else {
                            Text("いつもの (\(store.defaultSender.label))")
                        }
                    }
                    ForEach(store.senders) { sender in
                        let title = sender.label.isEmpty ? "(名前なし)" : sender.label
                        Button {
                            applySender(sender.id, to: [recipient.id])
                        } label: {
                            if recipient.senderID == sender.id {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                }
            }
            Divider()
            Button("複製") {
                duplicate(recipient)
            }
            Divider()
            Button("削除…", role: .destructive) {
                requestDelete([recipient.id], rows: rows)
            }
        }
    }

    private var deleteAlertTitle: String {
        if ui.pendingDeleteIDs.count == 1,
           let id = ui.pendingDeleteIDs.first,
           let recipient = store.recipients.first(where: { $0.id == id }) {
            let name = recipient.displayName.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "この宛先を削除しますか？" : "「\(name)」を削除しますか？"
        }
        return "選択中の \(ui.pendingDeleteIDs.count)件 の宛先を削除しますか？"
    }

    private func requestDelete(_ ids: Set<Recipient.ID>, rows: [Recipient]) {
        guard !ids.isEmpty else { return }
        if ids.count == 1, let id = ids.first,
           let target = store.recipients.first(where: { $0.id == id }), target.isBlank {
            performDelete(ids, rows: rows)
        } else {
            ui.pendingDeleteIDs = ids
        }
    }

    private func performDelete(_ ids: Set<Recipient.ID>, rows: [Recipient]) {
        let nextSelection = nextSelectionAfterDeleting(ids, in: rows)
        field = nil
        guard store.deleteSafely(ids, undo: undoManager) else { return }
        if let nextSelection {
            ui.selection = [nextSelection]
        } else {
            ui.selection.subtract(ids)
        }
    }

    private func nextSelectionAfterDeleting(_ ids: Set<Recipient.ID>, in rows: [Recipient]) -> Recipient.ID? {
        guard let firstIndex = rows.firstIndex(where: { ids.contains($0.id) }) else { return nil }
        let remaining = rows.filter { !ids.contains($0.id) }
        guard !remaining.isEmpty else { return nil }
        return remaining[min(firstIndex, remaining.count - 1)].id
    }

    private func applySender(_ senderID: UUID?, to ids: Set<Recipient.ID>) {
        for i in store.recipients.indices where ids.contains(store.recipients[i].id) {
            store.recipients[i].senderID = senderID
        }
    }

    private func duplicate(_ recipient: Recipient) {
        let copy = recipient.duplicated()
        if let idx = store.recipients.firstIndex(where: { $0.id == recipient.id }) {
            store.recipients.insert(copy, at: idx + 1)
        } else {
            store.recipients.append(copy)
        }
        ui.reveal(copy.id)
        DispatchQueue.main.async { field = .firstName }
    }

    private func add() {
        let r = Recipient()
        store.recipients.append(r)
        ui.reveal(r.id)
        DispatchQueue.main.async { field = .lastName }
    }
    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS)
            else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            ui.csvImportFileName = url.lastPathComponent
            ui.csvImportText = text
            ui.showCSVImport = true
        } catch {
            NSAlert(error: error).runModal()
        }
    }
    private func clearAddressBook() {
        guard !store.recipients.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "住所録を空にしますか？"
        alert.informativeText = "\(store.recipients.count)件の宛先をすべて削除します。差出人のパターンは残ります。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "空にする")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard store.deleteSafely(Set(store.recipients.map(\.id)), undo: undoManager) else { return }
        ui.selection = []
        ui.pendingDeleteIDs = []
    }
    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "年賀状住所録.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let csv = try CSVImporter.export(store.recipients, senders: store.senders)
            try csv.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

struct EmptyRecipients: View {
    @ObservedObject var ui: UIState
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.2.crop.square.stack").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("まず宛先を用意しましょう").font(.title3).bold()
            Text("Macの連絡先から取り込むか、\n左上の「宛先を追加」で1件ずつ入力できます。")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("連絡先から取り込む…") { ui.showContacts = true }.controlSize(.large).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension RecipientFilter {
    var symbol: String {
        switch self {
        case .all: "person.2"
        case .sending: "envelope"
        case .mourning: "minus.circle"
        case .needsReview: "exclamationmark.triangle"
        }
    }
}

private struct RecipientRow: View {
    let recipient: Recipient
    @Binding var sending: Bool

    var body: some View {
        HStack(spacing: 10) {
            Toggle("今年は送る", isOn: $sending)
                .toggleStyle(.checkbox).labelsHidden().disabled(recipient.isMourning)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(recipient.displayName.trimmingCharacters(in: .whitespaces).isEmpty
                         ? "名前未入力" : recipient.displayName).fontWeight(.medium)
                    if recipient.isMourning {
                        Text("喪中").font(.caption.bold()).fixedSize()
                            .padding(.horizontal, 5).background(.quaternary, in: Capsule())
                    }
                }
                Text(recipient.address1.isEmpty ? "住所未入力" : recipient.address1 + recipient.address2)
                    .font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let problem = recipient.problem {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help(problem).accessibilityLabel(problem)
            }
        }
        .padding(.vertical, 5)
    }
}

private struct BatchEditor: View {
    @EnvironmentObject var store: Store
    let selection: [Recipient]
    var onDelete: () -> Void

    var body: some View {
        let selectedIDs = Set(selection.map(\.id))
        Form {
            Section {
                ForEach(RecipientBatchAction.allCases, id: \.self) { action in
                    Button(action.rawValue) {
                        action.apply(to: selectedIDs, in: &store.recipients)
                    }
                    .disabled(!canApply(action))
                }
            } header: {
                Text("\(selection.count)件を一括変更")
            } footer: {
                Text("喪中の宛先は「送る」「送らない」の変更対象外です。喪中を解除すると、元の設定に戻ります。")
            }
            if store.senders.count > 1 {
                Section("差出人を一括変更") {
                    Button("いつもの (\(store.defaultSender.label))") {
                        applySender(nil, to: selectedIDs)
                    }
                    .disabled(selection.allSatisfy { $0.senderID == nil })
                    ForEach(store.senders) { sender in
                        Button(sender.label.isEmpty ? "(名前なし)" : sender.label) {
                            applySender(sender.id, to: selectedIDs)
                        }
                        .disabled(selection.allSatisfy { $0.senderID == sender.id })
                    }
                }
            }
            Section("選択中の宛先") {
                ForEach(selection) { recipient in
                    LabeledContent(recipient.displayName.trimmingCharacters(in: .whitespaces).isEmpty ? "名前未入力" : recipient.displayName,
                                   value: recipient.isMourning ? "喪中" : (recipient.isSending ? "送る" : "送らない"))
                }
            }
            Section {
                Button("選択中の \(selection.count)件 を削除…", role: .destructive, action: onDelete)
                    .buttonStyle(.borderless)
            }
        }
        .formStyle(.grouped)
    }

    private func applySender(_ senderID: UUID?, to ids: Set<Recipient.ID>) {
        for i in store.recipients.indices where ids.contains(store.recipients[i].id) {
            store.recipients[i].senderID = senderID
        }
    }

    private func canApply(_ action: RecipientBatchAction) -> Bool {
        selection.contains { recipient in
            switch action {
            case .send: !recipient.isMourning && !recipient.isSending
            case .skip: recipient.isSending
            case .markMourning: !recipient.isMourning
            case .clearMourning: recipient.isMourning
            }
        }
    }
}
