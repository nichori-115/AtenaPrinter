import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RecipientsStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState
    @FocusState private var field: RecipientEditor.Field?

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
                        store.removeRecipients([recipient.id])
                    }
                    .onSubmit { field = nil }
                    .id(recipient.id)
                    .frame(minWidth: 310, idealWidth: 330, maxWidth: 360)
                } else {
                    BatchEditor(selection: selected)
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
                    Button("Macの連絡先から取り込む…") { ui.showContacts = true }
                    Button("CSVファイルから取り込む…") { importCSV() }
                    Divider()
                    Button("CSVに書き出す (バックアップ)…") { exportCSV() }
                    Divider()
                    Button("住所録を空にする…") { clearAddressBook() }
                        .disabled(store.recipients.isEmpty)
                } label: { Label("取り込み", systemImage: "square.and.arrow.down") }
                .fixedSize()
            }
            .buttonStyle(.borderless).padding(.horizontal, 16).padding(.top, 12)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    TextField("名前・住所・郵便番号", text: $ui.search).textFieldStyle(.plain)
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
                Text("宛先 \(rows.count)件").font(.callout.bold()).foregroundStyle(.secondary)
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
                }
                .listStyle(.sidebar).scrollContentBackground(.hidden)
                .onChange(of: ui.selection, initial: true) {
                    if ui.selection.count == 1, let id = ui.selection.first {
                        proxy.scrollTo(id)
                    } else if ui.selection.count > 1 {
                        ui.showsEditor = true
                    }
                }
            }
        }
    }

    private func add() {
        let r = Recipient()
        store.recipients.append(r)
        ui.reveal(r.id)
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
        store.clearRecipients()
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

    var body: some View {
        Form {
            Section {
                ForEach(RecipientBatchAction.allCases, id: \.self) { action in
                    Button(action.rawValue) {
                        action.apply(to: Set(selection.map(\.id)), in: &store.recipients)
                    }
                    .disabled(!canApply(action))
                }
                Button("選択した宛先を削除", role: .destructive) { deleteSelected() }
            } header: {
                Text("\(selection.count)件を一括変更")
            } footer: {
                Text("喪中の宛先は「送る」「送らない」の変更対象外です。喪中を解除すると、元の設定に戻ります。")
            }
            Section("選択中の宛先") {
                ForEach(selection) { recipient in
                    LabeledContent(recipient.displayName, value: recipient.isMourning ? "喪中" : (recipient.isSending ? "送る" : "送らない"))
                }
            }
        }
        .formStyle(.grouped)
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

    private func deleteSelected() {
        let alert = NSAlert()
        alert.messageText = "選択した宛先を削除しますか？"
        alert.informativeText = "\(selection.count)件の宛先を住所録から削除します。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "削除")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        store.removeRecipients(Set(selection.map(\.id)))
    }
}
