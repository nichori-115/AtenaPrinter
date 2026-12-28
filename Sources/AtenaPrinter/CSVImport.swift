import SwiftUI
import AppKit

struct CSVImportSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.undoManager) private var undoManager
    @State private var suggesting = false
    @State private var suggestionStatus = ""
    @State private var includeDuplicates = false
    @Binding var isPresented: Bool
    let onImport: (Recipient.ID) -> Void
    @StateObject private var vm: CSVImportModel

    init(isPresented: Binding<Bool>, fileName: String, text: String, onImport: @escaping (Recipient.ID) -> Void) {
        _isPresented = isPresented
        self.onImport = onImport
        _vm = StateObject(wrappedValue: CSVImportModel(fileName: fileName, text: text))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CSVから取り込み").font(.title2).bold()
            Text(vm.fileName).fontWeight(.medium)
            Text("\(vm.rowCount)件").foregroundStyle(.secondary)
            Picker("読み方", selection: $vm.usesColumns) {
                Text("このアプリのCSV（見出しで判定）").tag(false)
                Text("列を指定する").tag(true)
            }
            .pickerStyle(.radioGroup).disabled(suggesting)
            if vm.usesColumns {
                if AddressExtraction.available {
                    HStack {
                        Button("未指定の列を推定", systemImage: "sparkles") {
                            suggesting = true
                            Task { @MainActor in
                                defer { suggesting = false }
                                do {
                                    let result = try await AddressExtraction.suggest(vm.headers, preserving: vm.map)
                                    suggestionStatus = result == vm.map ? "候補なし" : "列の対応を確認してください"
                                    vm.map = result
                                } catch { suggestionStatus = "手動で列を指定してください" }
                            }
                        }.disabled(suggesting)
                        if suggesting { ProgressView().controlSize(.small) }
                        Text(suggestionStatus).foregroundStyle(.secondary)
                    }
                }
                ScrollView { columnPickers }.frame(height: 164).disabled(suggesting)
            }
            if let parseError = vm.parseError {
                Text(parseError).foregroundStyle(.red).font(.callout)
            } else {
                preview
            }
            HStack {
                Spacer()
                Button("キャンセル") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button("取り込む（\(accepted.count)件）") { importRows() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(suggesting || accepted.isEmpty || vm.parseError != nil)
            }
        }
        .padding(20).frame(width: 680, height: 550)
        .onAppear { vm.refresh(senders: store.senders) }
        .onChange(of: vm.usesColumns) { vm.refresh(senders: store.senders) }
        .onChange(of: vm.map) { vm.refresh(senders: store.senders) }
    }

    private var columnPickers: some View {
        VStack(alignment: .leading, spacing: 8) {
            columnPicker("郵便番号", selection: $vm.map.postalCode)
            columnPicker("住所", selection: $vm.map.address1)
            columnPicker("住所2", selection: $vm.map.address2)
            columnPicker("姓", selection: $vm.map.lastName)
            columnPicker("名", selection: $vm.map.firstName)
            columnPicker("氏名", selection: $vm.map.fullName)
            columnPicker("敬称", selection: $vm.map.honorific)
            ForEach(vm.map.renmei.indices, id: \.self) { i in
                HStack {
                    Picker("連名 \(i + 1)", selection: renmeiBinding(i)) {
                        ForEach(Array(vm.headers.enumerated()), id: \.offset) { column, header in
                            Text(headerLabel(header, column)).tag(column)
                        }
                    }
                    Button("連名列を削除", systemImage: "minus.circle.fill") {
                        vm.map.renmei.remove(at: i)
                    }.labelStyle(.iconOnly)
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            Button("連名の列を追加") {
                vm.map.renmei.append(0)
            }
            .buttonStyle(.borderless)
            .disabled(vm.headers.isEmpty)
        }
    }

    private var duplicates: Set<UUID> {
        Set(vm.preview.duplicates(comparedTo: store.recipients).map(\.id))
    }

    private var accepted: [Recipient] {
        let skip = duplicates
        return includeDuplicates ? vm.preview : vm.preview.filter { !skip.contains($0.id) }
    }

    private var preview: some View {
        let repeated = duplicates
        return VStack(alignment: .leading) {
            if !repeated.isEmpty {
                Toggle("重複候補 \(repeated.count)件も追加", isOn: $includeDuplicates)
            }
            Table(vm.preview) {
                TableColumn("氏名") { Text($0.displayName) }.width(115)
                TableColumn("郵便番号", value: \.postalCode).width(85)
                TableColumn("住所") { row in Text(row.address1 + " " + row.address2).help(row.address1 + " " + row.address2) }
                TableColumn("確認") { row in
                    Text(repeated.contains(row.id) ? "重複候補" : row.problem ?? "新規")
                }.width(82)
            }
        }
    }

    private func columnPicker(_ title: String, selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text("使わない").tag(Int?.none)
            ForEach(Array(vm.headers.enumerated()), id: \.offset) { column, header in
                Text(headerLabel(header, column)).tag(Optional(column))
            }
        }
    }

    private func headerLabel(_ header: String, _ column: Int) -> String {
        header.isEmpty ? "列\(column + 1)" : header
    }

    private func renmeiBinding(_ index: Int) -> Binding<Int> {
        Binding(get: { vm.map.renmei.indices.contains(index) ? vm.map.renmei[index] : 0 },
                set: { if vm.map.renmei.indices.contains(index) { vm.map.renmei[index] = $0 } })
    }

    private func importRows() {
        do {
            let (_, unresolved) = try CSVImporter.recipients(from: vm.text, senders: store.senders, kind: vm.kind)
            if !unresolved.isEmpty {
                let alert = NSAlert()
                alert.messageText = "一致する差出人を特定できません"
                alert.informativeText = "該当するパターン：\(unresolved.sorted().joined(separator: "、"))\nこの宛先には「いつもの差出人」を使います。"
                alert.addButton(withTitle: "キャンセル")
                alert.addButton(withTitle: "取り込む")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            let new = accepted
            guard store.appendSafely(new, undo: undoManager) else { return }
            if let first = new.first { onImport(first.id) }
            isPresented = false
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

@MainActor
final class CSVImportModel: ObservableObject {
    let fileName: String
    let text: String
    let headers: [String]
    let rowCount: Int
    @Published var usesColumns = false
    @Published var map = CSVColumnMap()
    @Published var preview: [Recipient] = []
    @Published var parseError: String?

    var kind: CSVImportKind { usesColumns ? .columns(map) : .appHeaders }

    init(fileName: String, text: String) {
        self.fileName = fileName
        self.text = text
        let table = CSVImporter.table(from: text)
        headers = table.headers
        rowCount = table.rows.count
        map = CSVImporter.guessMap(headers: table.headers)
        usesColumns = map.fullName != nil || map.lastName == nil || map.address1 == nil
    }

    func refresh(senders: [Sender]) {
        do {
            preview = try CSVImporter.recipients(from: text, senders: senders, kind: kind).recipients
            parseError = nil
        } catch {
            preview = []
            parseError = error.localizedDescription
        }
    }
}
