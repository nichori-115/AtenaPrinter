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
        case .recipients: "宛先"
        case .sender: "差出人"
        case .print: "印刷"
        }
    }
}

final class UIState: ObservableObject {
    @Published var step: Step = .recipients {
        didSet {
            guard step != oldValue else { return }
            grid = false
            if step == .print { selectionOnly = false }
            if step == .recipients { selectCurrent() }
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
    /// The person on the postcard. Every tab shows the same one.
    @Published var currentID: Recipient.ID?
    /// Rows left in the address list by its filter and search.
    @Published var visibleIDs: [Recipient.ID] = []
    @Published var editingSenderID: UUID?
    @Published var pendingDeleteIDs: Set<Recipient.ID> = []

    func reveal(_ id: Recipient.ID) {
        filter = .all
        search = ""
        selection = [id]
        currentID = id
        showsEditor = true
    }

    /// Keeps the selection and the postcard on people the list still shows.
    func listChanged(_ ids: [Recipient.ID]) {
        visibleIDs = ids
        let remaining = selection.intersection(ids)
        if remaining.isEmpty, let first = ids.first {
            selection = [first]
        } else if remaining != selection {
            selection = remaining
        }
        selectionChanged()
    }

    func selectionChanged() {
        if let currentID, selection.contains(currentID) { return }
        currentID = visibleIDs.first(where: selection.contains)
    }

    /// Back in the address list, select the person last shown in another tab.
    private func selectCurrent() {
        guard let currentID, !selection.contains(currentID) else { return }
        selection = [currentID]
        if !visibleIDs.contains(currentID) { filter = .all; search = "" }
    }

    @MainActor func printTargets(in store: Store) -> [Recipient] {
        selectionOnly ? store.printTargets.filter { selection.contains($0.id) } : store.printTargets
    }

    @MainActor func current(in store: Store) -> Recipient? {
        store.recipients.first { $0.id == currentID }
            ?? (step == .print ? printTargets(in: store).first : store.recipients.first)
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
                HStack(spacing: 0) {
                    Group {
                        switch ui.step {
                        case .recipients: RecipientsStep(ui: ui)
                        case .sender: SenderStep(ui: ui)
                        case .print: PrintStep(ui: ui)
                        }
                    }
                    .frame(width: 600)
                    .frame(maxHeight: .infinity)
                    Divider()
                    // One pane outside the tabs, so the postcard never moves between them.
                    PostcardPane(ui: ui)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(PreviewPaperBackground())
                }
                .toolbar { StepTabs(step: $ui.step) }
                .onChange(of: ui.step) {
                    // Open the pattern this person's card uses, so the card itself stays the same.
                    if ui.step == .sender, let person = ui.current(in: store) {
                        ui.editingSenderID = store.sender(for: person).id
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

/// The segmented control has its own background; hide the glass the toolbar adds behind it.
struct StepTabs: ToolbarContent {
    @Binding var step: Step

    var body: some ToolbarContent {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .principal) { picker }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) { picker }
        }
        #else
        ToolbarItem(placement: .principal) { picker }
        #endif
    }

    private var picker: some View {
        Picker("画面", selection: $step) {
            ForEach(Step.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().frame(width: 340)
    }
}

// MARK: - 宛先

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
                TextField("住所", text: $recipient.address1, prompt: Text("架空県見本市サンプル町1-2-3"))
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

// MARK: - 差出人

struct SenderStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    private var editingID: UUID? { ui.editingSenderID ?? store.defaultSenderID }

    var body: some View {
        let sender = store.senderBinding(editingID)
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

// MARK: - 印刷

struct PrintStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    var body: some View {
        let all = store.printTargets
        let selected = all.filter { ui.selection.contains($0.id) }
        let targets = ui.printTargets(in: store)
        // Only a card that will really be sent can be test printed.
        let current = ui.current(in: store).flatMap { person in targets.first { $0.id == person.id } }
        let mourning = store.recipients.filter(\.isMourning).count
        let off = store.recipients.filter { !$0.selected && !$0.isMourning }.count
        let problems = targets.filter { $0.problem != nil }
        let cramped = targets.filter { $0.problem == nil && Postcard.addressWarning($0, settings: store.settings) != nil }
        let duplicates = targets.duplicates(comparedTo: [])
        Form {
            Section {
                Picker("印刷対象", selection: $ui.selectionOnly) {
                    Text("送る全員 · \(all.count)枚").tag(false)
                    Text("選択中 · \(selected.count)枚").tag(true)
                }.pickerStyle(.segmented).onChange(of: ui.selectionOnly) {
                    if current == nil, let first = targets.first { ui.currentID = first.id }
                }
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
                    }.disabled(current == nil || ui.grid)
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
