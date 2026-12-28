import SwiftUI
import AppKit

@main
struct AtenaPrinterApp: App {
    @StateObject private var store = Store()
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        ZipLookup.shared.start()
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
    }
    var body: some Scene {
        WindowGroup("年賀状 宛名印刷") {
            ContentView().environmentObject(store)
                .tint(.accentColor)
                .frame(minWidth: 1040, minHeight: 540)
        }
        .defaultSize(width: 1180, height: 720)
        .windowToolbarStyle(.unified)
    }
}

// MARK: - UI state (no @State: builds without Xcode's SwiftUI macros)

enum Step: Int, CaseIterable, Identifiable {
    case recipients, sender, print
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .recipients: "① 宛先"
        case .sender: "② 差出人"
        case .print: "③ 印刷"
        }
    }
}

final class UIState: ObservableObject {
    @Published var step: Step = .recipients {
        didSet {
            if step == .print { selectionOnly = false; grid = false; previewIndex = 0 }
        }
    }
    @Published var selection: Set<Recipient.ID> = []
    @Published var filter: RecipientFilter = .all
    @Published var search = ""
    @Published var showsEditor = true
    @Published var zoom: CGFloat = 1
    @Published var showPaste = false
    @Published var grid = false
    @Published var selectionOnly = false
    @Published var showContacts = false
    @Published var showCSVImport = false
    @Published var csvImportFileName = ""
    @Published var csvImportText = ""
    @Published var showStorage = false
    @Published var previewIndex = 0
    @Published var editingSenderID: UUID?
    @Published var pendingDeleteIDs: Set<Recipient.ID> = []

    func reveal(_ id: Recipient.ID) {
        filter = .all
        search = ""
        selection = [id]
        showsEditor = true
    }
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject var store: Store
    @StateObject private var ui = UIState()

    var body: some View {
        Group {
            switch store.accessState {
            case .ready:
                Group {
                    switch ui.step {
                    case .recipients: RecipientsStep(ui: ui)
                    case .sender: SenderStep(ui: ui)
                    case .print: PrintStep(ui: ui)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("", selection: $ui.step) {
                            ForEach(Step.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).frame(width: 340)
                    }
                }
                .sheet(isPresented: $ui.showPaste) {
                    PasteRecipientSheet(onImport: ui.reveal)
                }
                .sheet(isPresented: $ui.showContacts) {
                    ContactsImportSheet(isPresented: $ui.showContacts, onImport: ui.reveal)
                }
                .sheet(isPresented: $ui.showCSVImport) {
                    CSVImportSheet(isPresented: $ui.showCSVImport, fileName: ui.csvImportFileName,
                                   text: ui.csvImportText, onImport: ui.reveal)
                }
                .sheet(isPresented: $ui.showStorage) {
                    StorageSettingsSheet(isPresented: $ui.showStorage)
                }
                .background {
                    Group {
                        Button("") { ui.step = .recipients }.keyboardShortcut("1", modifiers: .command)
                        Button("") { ui.step = .sender }.keyboardShortcut("2", modifiers: .command)
                        Button("") { ui.step = .print }.keyboardShortcut("3", modifiers: .command)
                    }
                    .hidden()
                }
            case .missingCustomFile(let url):
                MissingFileView(url: url)
            case .unreadableFile(let url, let message):
                UnreadableFileView(url: url, message: message)
            }
        }
    }
}

// MARK: - ① 宛先

struct RecipientEditor: View {
    enum Field: Hashable {
        case lastName, firstName, family(UUID), postalCode, address, building
    }

    @Binding var recipient: Recipient
    @FocusState.Binding var field: Field?
    var senders: [Sender]
    var defaultSender: Sender
    var onDelete: () -> Void
    private let honorifics = ["様", "御中", "先生", "殿"]

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("姓", text: $recipient.lastName, prompt: Text("山田"))
                        .focused($field, equals: .lastName)
                    TextField("名", text: $recipient.firstName, prompt: Text("太郎"))
                        .focused($field, equals: .firstName)
                }
                ForEach(Array(recipient.renmei.enumerated()), id: \.element.id) { i, name in
                    HStack {
                        TextField("連名 \(i + 1)", text: $recipient.renmei[textFor: name.id], prompt: Text("名のみ（別姓は「佐藤 花子」）"))
                            .focused($field, equals: .family(name.id))
                        Button {
                            if field == .family(name.id) { field = nil }
                            recipient.renmei.removeAll { $0.id == name.id }
                        } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
                if recipient.renmei.count < 5 {
                    Button { recipient.renmei.append(GivenName()) } label: { Label("ご家族を連名で追加", systemImage: "person.badge.plus") }
                        .buttonStyle(.borderless)
                }
                Picker("敬称", selection: $recipient.honorific) {
                    ForEach(honorifics, id: \.self) { Text($0).tag($0) }
                    if !honorifics.contains(recipient.honorific) {
                        Text(recipient.honorific).tag(recipient.honorific)
                    }
                }
            } header: { Text("お名前") } footer: {
                if !recipient.renmei.isEmpty {
                    Text("夫婦別姓などは連名に「姓 名」（スペース区切り）と入れると別姓で印刷されます。").font(.caption)
                }
            }

            Section {
                ZipAddressFields(postalCode: $recipient.postalCode, address: $recipient.address1, focus: $field)
                TextField("住所", text: $recipient.address1, prompt: Text("架空県見本市見本町1-1"))
                    .focused($field, equals: .address)
                TextField("建物名・部屋番号", text: $recipient.address2, prompt: Text("〇〇マンション101"))
                    .focused($field, equals: .building)
            } header: { Text("ご住所") } footer: {
                Text("郵便番号で住所を補完。番地は数字のままで入力できます。").font(.caption)
            }

            if senders.count > 1 {
                Section {
                    Picker("差出人", selection: $recipient.senderID) {
                        Text("いつもの (\(defaultSender.label))").tag(UUID?.none)
                        ForEach(senders) { s in Text(s.label).tag(Optional(s.id)) }
                    }
                }
            }
            Section {
                Toggle("今年は送る", isOn: $recipient.isSending).disabled(recipient.isMourning)
                Toggle("喪中（今年は送らない）", isOn: $recipient.isMourning)
                YearHistory(recipient: $recipient)
                Button("この宛先を削除", role: .destructive, action: onDelete).buttonStyle(.borderless)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - ② 差出人

struct SenderStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    private var editingID: UUID? { ui.editingSenderID ?? store.defaultSenderID }

    var body: some View {
        let sender = store.senderBinding(editingID)
        HStack(alignment: .top, spacing: 24) {
            Form {
                Section {
                    Picker("パターン", selection: Binding(get: { editingID }, set: { ui.editingSenderID = $0 })) {
                        ForEach(store.senders) { s in
                            Text("\(s.label.isEmpty ? "名前なし" : s.label) · \(store.recipients.filter { store.sender(for: $0).id == s.id }.count)件").tag(Optional(s.id))
                        }
                    }
                    .pickerStyle(.menu)
                    HStack {
                        Button { addPattern() } label: { Label("複製", systemImage: "doc.on.doc") }
                        Spacer()
                        if editingID == store.defaultSenderID {
                            Label("いつもの差出人", systemImage: "star.fill").foregroundStyle(.orange).font(.callout)
                        } else {
                            Button("いつもの差出人にする") { store.defaultSenderID = editingID }
                        }
                    }
                    .buttonStyle(.borderless)
                } header: { Text("差出人のパターン") } footer: {
                    Text("指定のない宛先には「いつもの差出人」を使います。")
                        .font(.caption)
                }

                Section {
                    TextField("パターン名", text: sender.label, prompt: Text("家族"))
                    Toggle("あて名面に差出人を印刷する", isOn: sender.enabled)
                } footer: {
                    Text("裏面に印刷する場合はオフ。").font(.caption)
                }
                if sender.wrappedValue.enabled {
                    Section("お名前") {
                        TextField("姓", text: sender.lastName, prompt: Text("田中"))
                        ForEach(Array(sender.wrappedValue.givenNames.enumerated()), id: \.element.id) { j, name in
                            HStack {
                                TextField(j == 0 ? "名" : "連名 \(j)", text: sender.givenNames[textFor: name.id],
                                          prompt: Text(j == 0 ? "誠" : "名のみ（別姓は「佐藤 花子」）"))
                                if j > 0 {
                                    Button { sender.wrappedValue.givenNames.removeAll { $0.id == name.id } } label: { Image(systemName: "minus.circle.fill") }
                                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .id(sender.wrappedValue.id)
                        if sender.wrappedValue.givenNames.count < 6 {
                            Button { sender.wrappedValue.givenNames.append(GivenName()) } label: { Label("家族を連名で追加", systemImage: "person.badge.plus") }
                                .buttonStyle(.borderless)
                        }
                    }
                    Section("ご住所") {
                        ZipAddressFields(postalCode: sender.postalCode, address: sender.address1)
                            .id(editingID)
                        TextField("住所", text: sender.address1)
                        TextField("建物名・部屋番号", text: sender.address2)
                    }
                }
                if store.senders.count > 1 {
                    Section {
                        Button("このパターンを削除", role: .destructive) { deletePattern() }.buttonStyle(.borderless)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 420)

            VStack {
                PostcardView(recipient: store.recipients.first(where: { ui.selection.contains($0.id) }) ?? store.recipients.first ?? .sample,
                             sender: sender.wrappedValue, settings: store.settings)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                    .frame(maxWidth: 380)
                let users = store.recipients.filter { store.sender(for: $0).id == editingID }.count
                Text("このパターンを使う宛先: \(users)件").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .padding()
    }

    private func addPattern() {
        // Start from a copy of the current pattern: usually only the names change.
        var s = store.senderBinding(editingID).wrappedValue
        s.id = UUID(); s.label = "パターン\(store.senders.count + 1)"
        store.senders.append(s)
        ui.editingSenderID = s.id
    }
    private func deletePattern() {
        guard let id = editingID, store.senders.count > 1 else { return }
        let affected = store.recipients.filter { store.sender(for: $0).id == id }.count
        let replacement = id == store.defaultSenderID ? store.senders.first { $0.id != id } : store.defaultSender
        let alert = NSAlert()
        alert.messageText = "差出人パターンを削除しますか？"
        alert.informativeText = "\(affected)件の差出人が「\(replacement?.label ?? "")」に変わります。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "削除")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        store.senders.removeAll { $0.id == id }
        for i in store.recipients.indices where store.recipients[i].senderID == id { store.recipients[i].senderID = nil }
        if store.defaultSenderID == id { store.defaultSenderID = store.senders.first?.id }
        ui.editingSenderID = store.defaultSenderID
    }
}

// MARK: - ③ 印刷

struct PrintStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    var body: some View {
        let all = store.printTargets
        let selected = all.filter { ui.selection.contains($0.id) }
        let targets = ui.selectionOnly ? selected : all
        let current = targets.preview(at: ui.previewIndex)
        let mourning = store.recipients.filter(\.isMourning).count
        let off = store.recipients.filter { !$0.selected && !$0.isMourning }.count
        let problems = targets.filter { $0.problem != nil }
        let cramped = targets.filter { $0.problem == nil && Postcard.addressWarning($0, settings: store.settings) != nil }
        let duplicates = targets.duplicates(comparedTo: [])
        HStack(alignment: .top, spacing: 24) {
            Form {
                Section {
                    Picker("印刷対象", selection: $ui.selectionOnly) {
                        Text("送る全員 · \(all.count)枚").tag(false)
                        Text("選択中 · \(selected.count)枚").tag(true)
                    }.pickerStyle(.segmented).onChange(of: ui.selectionOnly) { ui.previewIndex = 0 }
                    if mourning + off > 0 {
                        Text("対象外　喪中 \(mourning)件・送らない \(off)件").font(.callout).foregroundStyle(.secondary)
                    }
                    review("入力不備", problems)
                    review("住所の縮小", cramped)
                    review("重複候補", duplicates)
                }

                Section {
                    StepRow(n: 1, title: "普通紙で試し刷り",
                            detail: "表示中の1枚をはがきに重ねて確認。") {
                        Button("試し刷り", systemImage: "printer") {
                            if let f = current { Printer.print([f], senderFor: store.sender(for:), settings: store.settings) }
                        }.disabled(targets.isEmpty || ui.grid)
                    }
                    StepRow(n: 2, title: "ずれていたら補正", detail: "印字を動かす方向を選びます。") {
                        if store.settings.offsetX != 0 || store.settings.offsetY != 0 {
                            Button("0に戻す") {
                                store.settings.offsetX = 0
                                store.settings.offsetY = 0
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        offset("横", $store.settings.offsetX, "left", "right")
                        Spacer()
                        offset("縦", $store.settings.offsetY, "up", "down")
                    }
                    PrinterCorrections(settings: $store.settings)
                    StepRow(n: 3, title: "はがきをセットして本番印刷",
                            detail: "中央にセット・はがき・片面・100%・フチなしオフ") {
                        Button("\(targets.count)枚を印刷") {
                            guard confirm(problems.count, duplicates.count) else { return }
                            Printer.print(targets, senderFor: store.sender(for:), settings: store.settings)
                        }
                            .buttonStyle(.borderedProminent).disabled(targets.isEmpty)
                    }
                    Label("用紙や給紙で位置が変わります。先に試し刷りを。", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                } header: { Text("印刷の手順") }

                Section {
                    Button { Printer.exportPDF(targets, senderFor: store.sender(for:), settings: store.settings) } label: {
                        Label("PDFで保存（コンビニ印刷・確認用）", systemImage: "doc.richtext")
                    }.disabled(targets.isEmpty)
                }

                Section {
                    DisclosureGroup("文字と配置の設定") {
                        let fonts = PrintSettings.availableFonts()
                        Picker("書体", selection: $store.settings.fontName) {
                            ForEach(fonts) { font in
                                Text(font.label).tag(font.id)
                            }
                            if !fonts.contains(where: { $0.id == store.settings.fontName }) {
                                Text(store.settings.fontName).tag(store.settings.fontName)
                            }
                        }
                        Picker("住所の数字", selection: $store.settings.addressDigits) {
                            Text("漢数字").tag(AddressDigitStyle.kanji)
                            Text("算用数字（縦中横）").tag(AddressDigitStyle.tatechuyoko)
                        }
                        Picker("連名の名の揃え方", selection: $store.settings.nameAlign) {
                            Text("頭揃え").tag(NameAlign.top)
                            Text("均等割付").tag(NameAlign.justify)
                        }
                        Picker("1文字の名", selection: $store.settings.singleCharPosition) {
                            Text("上に詰める").tag(SingleCharPosition.top)
                            Text("真ん中").tag(SingleCharPosition.center)
                        }
                        Toggle("連名4人以上は「ご家族様」にまとめる", isOn: $store.settings.familyAbbreviation)
                        Toggle("差出人4人以上は「家族一同」にまとめる", isOn: $store.settings.senderFamilyAbbreviation)
                        Toggle("プレビューに郵便番号枠を表示", isOn: $store.settings.showGuides)
                        ZipDataSettingRow()
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("住所録の保存場所")
                                Text(store.locationShortLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("設定…") { ui.showStorage = true }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 420)

            VStack(spacing: 10) {
                if targets.isEmpty {
                    Text("印刷する宛先がありません").foregroundStyle(.secondary).frame(maxHeight: .infinity)
                } else {
                    let i = min(ui.previewIndex, targets.count - 1)
                    if ui.grid {
                        PrintGrid(targets: targets, ui: ui)
                    } else {
                        PostcardView(recipient: targets[i], sender: store.sender(for: targets[i]), settings: store.settings)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            .frame(maxWidth: 380)
                        HStack {
                            Button("前の宛先", systemImage: "chevron.left") { ui.previewIndex = max(0, i - 1) }.labelStyle(.iconOnly)
                                .disabled(i == 0).keyboardShortcut(.leftArrow, modifiers: .command)
                            Text("\(i + 1) / \(targets.count)  \(targets[i].displayName)").monospacedDigit().frame(minWidth: 180)
                            Button("次の宛先", systemImage: "chevron.right") { ui.previewIndex = min(targets.count - 1, i + 1) }.labelStyle(.iconOnly)
                                .disabled(i >= targets.count - 1).keyboardShortcut(.rightArrow, modifiers: .command)
                        }
                    }
                    Button(ui.grid ? "1枚表示" : "一覧", systemImage: ui.grid ? "rectangle.portrait" : "square.grid.2x2") { ui.grid.toggle() }
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .padding()
    }
    @ViewBuilder private func review(_ title: String, _ rows: [Recipient]) -> some View {
        if !rows.isEmpty {
            Menu {
                ForEach(rows) { row in
                    Button("\(row.displayName)　\(row.problem ?? row.address1)") {
                        ui.selectionOnly = false
                        ui.reveal(row.id)
                        ui.step = .recipients
                    }
                }
            } label: { Label("\(title) · \(rows.count)件", systemImage: "exclamationmark.triangle") }
        }
    }

    private func offset(_ title: String, _ value: Binding<Double>, _ minus: String, _ plus: String) -> some View {
        HStack(spacing: 4) {
            Button { value.wrappedValue -= 0.5 } label: { Image(systemName: "arrow." + minus) }
                .disabled(value.wrappedValue <= -10).accessibilityLabel(title + " −0.5 mm")
            Text("\(title) \(value.wrappedValue, specifier: "%+.1f") mm").monospacedDigit()
            Button { value.wrappedValue += 0.5 } label: { Image(systemName: "arrow." + plus) }
                .disabled(value.wrappedValue >= 10).accessibilityLabel(title + " +0.5 mm")
        }.buttonStyle(.bordered)
    }

    private func confirm(_ missing: Int, _ repeated: Int) -> Bool {
        guard missing + repeated > 0 else { return true }
        let alert = NSAlert()
        alert.messageText = "要確認の宛先も印刷しますか？"
        alert.informativeText = "入力不備 \(missing)件・重複候補 \(repeated)件"
        alert.addButton(withTitle: "戻る")
        alert.addButton(withTitle: "印刷を続ける")
        return alert.runModal() == .alertSecondButtonReturn
    }

}

struct StepRow<Trailing: View>: View {
    var n: Int; var title: String; var detail: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.callout.bold()).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(.red.opacity(0.85)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 2)
    }
}
