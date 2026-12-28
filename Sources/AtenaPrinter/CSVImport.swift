import SwiftUI
import AppKit

struct CSVImportSheet: View {
    @EnvironmentObject var store: Store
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
            .pickerStyle(.radioGroup)
            if vm.usesColumns {
                columnPickers
            }
            if let parseError = vm.parseError {
                Text(parseError).foregroundStyle(.red).font(.callout)
            } else {
                preview
            }
            HStack {
                Spacer()
                Button("キャンセル") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button("取り込む") { importRows() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(vm.preview.isEmpty || vm.parseError != nil)
            }
        }
        .padding(20).frame(width: 460)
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
                    Button {
                        vm.map.renmei.remove(at: i)
                    } label: { Image(systemName: "minus.circle.fill") }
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

    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("先頭の宛先").font(.callout).foregroundStyle(.secondary)
            if vm.preview.isEmpty {
                Text("取り込める宛先がありません").foregroundStyle(.secondary)
            } else {
                ForEach(Array(vm.preview.prefix(3).enumerated()), id: \.offset) { _, recipient in
                    Text(recipient.displayName.trimmingCharacters(in: .whitespaces).isEmpty
                         ? "名前未入力" : recipient.displayName)
                }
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
            let (new, unresolved) = try CSVImporter.recipients(from: vm.text, senders: store.senders, kind: vm.kind)
            if !unresolved.isEmpty {
                let alert = NSAlert()
                alert.messageText = "一致する差出人を特定できません"
                alert.informativeText = "該当するパターン：\(unresolved.sorted().joined(separator: "、"))\nこの宛先には「いつもの差出人」を使います。"
                alert.addButton(withTitle: "キャンセル")
                alert.addButton(withTitle: "取り込む")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            store.recipients.append(contentsOf: new)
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
        usesColumns = map.lastName == nil && map.fullName == nil && map.address1 == nil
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
