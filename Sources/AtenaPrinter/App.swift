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
                .tint(Color(red: 0.74, green: 0.25, blue: 0.20))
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
    @Published var step: Step = .recipients
    @Published var selection: Set<Recipient.ID> = []
    @Published var filter: RecipientFilter = .all
    @Published var search = ""
    @Published var showsEditor = true
    @Published var zoom: CGFloat = 1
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
                Text("郵便番号を入れると住所が自動で入ります。番地の数字はそのまま入力してください（印刷時に漢数字か算用数字（縦中横）を選べます）。").font(.caption)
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
                            Text(s.label.isEmpty ? "(名前なし)" : s.label).tag(Optional(s.id))
                        }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Button { addPattern() } label: { Label("パターンを追加", systemImage: "plus") }
                        Spacer()
                        if editingID == store.defaultSenderID {
                            Label("いつもの差出人", systemImage: "star.fill").foregroundStyle(.orange).font(.callout)
                        } else {
                            Button("いつもの差出人にする") { store.defaultSenderID = editingID }
                        }
                    }
                    .buttonStyle(.borderless)
                } header: { Text("差出人のパターン") } footer: {
                    Text("例：「家族」「自分だけ」「実家」。宛先ごとに使うパターンを選べます。選ばなければ「いつもの差出人」になります。")
                        .font(.caption)
                }

                Section {
                    TextField("パターン名", text: sender.label, prompt: Text("家族"))
                    Toggle("あて名面に差出人を印刷する", isOn: sender.enabled)
                } footer: {
                    Text("文面（裏面）に住所を入れている場合はオフにしてください。").font(.caption)
                }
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
        let targets = store.printTargets
        let mourning = store.recipients.filter(\.isMourning).count
        let off = store.recipients.filter { !$0.selected && !$0.isMourning }.count
        let problems = targets.filter { $0.problem != nil }.count
        let crampedAddresses = targets.filter {
            $0.problem == nil && Postcard.addressWarning($0, settings: store.settings) != nil
        }.count
        HStack(alignment: .top, spacing: 24) {
            Form {
                Section {
                    LabeledContent("印刷する枚数") { Text("\(targets.count)枚").font(.title3.bold()).monospacedDigit() }
                    if mourning + off > 0 {
                        Text("喪中 \(mourning)件・送らない \(off)件 は除外しています").font(.caption).foregroundStyle(.secondary)
                    }
                    if problems > 0 {
                        HStack {
                            Label("住所や郵便番号が未入力の宛先が \(problems)件 あります", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange).font(.callout)
                            Spacer()
                            Button("確認する") {
                                ui.filter = .needsReview
                                ui.search = ""
                                ui.step = .recipients
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if crampedAddresses > 0 {
                        Label("住所が長く、文字を小さくして印刷する宛先が \(crampedAddresses)件 あります",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).font(.callout)
                    }
                }

                Section {
                    StepRow(n: 1, title: "普通紙で試し刷り",
                            detail: "1枚目だけを印刷します。実物のはがきに重ねて位置を確認してください。") {
                        Button("試し刷り") {
                            if let f = targets.first { Printer.print([f], senderFor: store.sender(for:), settings: store.settings) }
                        }.disabled(targets.isEmpty)
                    }
                    StepRow(n: 2, title: "ずれていたら補正", detail: "右にずれたら「横」を−に、下にずれたら「縦」を−にします。") {
                        if store.settings.offsetX != 0 || store.settings.offsetY != 0 {
                            Button("0に戻す") {
                                store.settings.offsetX = 0
                                store.settings.offsetY = 0
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Stepper(value: $store.settings.offsetX, in: -10...10, step: 0.5) {
                        Text("横  \(store.settings.offsetX, specifier: "%+.1f") mm").monospacedDigit()
                    }
                    Stepper(value: $store.settings.offsetY, in: -10...10, step: 0.5) {
                        Text("縦  \(store.settings.offsetY, specifier: "%+.1f") mm").monospacedDigit()
                    }
                    StepRow(n: 3, title: "はがきをセットして本番印刷",
                            detail: "用紙サイズ「はがき」（※「フチなし」は自動拡大されるため不可）・片面・100% になっていることを確認してください。") {
                        Button("\(targets.count)枚を印刷") { Printer.print(targets, senderFor: store.sender(for:), settings: store.settings) }
                            .buttonStyle(.borderedProminent).disabled(targets.isEmpty)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.callout)
                        Text("本番のはがきに印刷する前に、必ず普通紙などで試し刷りして位置を確認してください。特に左下の差出人郵便番号枠には統一規格がなく、はがきの種類（年賀／通常／絵入り等）や給紙によってずれることがあります。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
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
                    PostcardView(recipient: targets[i], sender: store.sender(for: targets[i]), settings: store.settings)
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                        .frame(maxWidth: 380)
                    HStack {
                        Button { ui.previewIndex = max(0, i - 1) } label: { Image(systemName: "chevron.left") }
                            .disabled(i == 0).keyboardShortcut(.leftArrow, modifiers: .command)
                        Text("\(i + 1) / \(targets.count)  \(targets[i].displayName)").monospacedDigit().frame(minWidth: 180)
                        Button { ui.previewIndex = min(targets.count - 1, i + 1) } label: { Image(systemName: "chevron.right") }
                            .disabled(i >= targets.count - 1).keyboardShortcut(.rightArrow, modifiers: .command)
                    }
                    Text("⌘← / ⌘→ で1枚ずつ確認できます").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .padding()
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
