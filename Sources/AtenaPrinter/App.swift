import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct AtenaPrinterApp: App {
    @StateObject private var store = Store()
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
    }
    var body: some Scene {
        WindowGroup("年賀状 宛名印刷") {
            ContentView().environmentObject(store).frame(minWidth: 1040, minHeight: 680)
        }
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
    @Published var selection: Recipient.ID?
    @Published var search = ""
    @Published var showContacts = false
    @Published var previewIndex = 0
    @Published var editingSenderID: UUID?
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject var store: Store
    @StateObject private var ui = UIState()

    var body: some View {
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
        .sheet(isPresented: $ui.showContacts) { ContactsImportSheet(isPresented: $ui.showContacts) }
        .onAppear { if ui.selection == nil { ui.selection = store.recipients.first?.id } }
    }
}

// MARK: - ① 宛先

struct RecipientsStep: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState

    private var rows: [Recipient] {
        let q = ui.search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.recipients }
        return store.recipients.filter { ($0.displayName + $0.address1 + $0.address2 + $0.postalCode).contains(q) }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("名前・住所で検索", text: $ui.search).textFieldStyle(.plain)
                }
                .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7)).padding(10)

                if store.recipients.isEmpty {
                    EmptyRecipients(ui: ui)
                } else {
                    Table(rows, selection: $ui.selection) {
                        TableColumn("送る") { r in
                            Toggle("", isOn: store.binding(r.id, \.selected)).labelsHidden()
                        }.width(36)
                        TableColumn("お名前") { r in
                            HStack(spacing: 4) {
                                Text(r.displayName.trimmingCharacters(in: .whitespaces).isEmpty ? "(未入力)" : r.displayName)
                                if r.isMourning { Tag("喪中", .gray) }
                            }
                            .foregroundStyle(r.isMourning || !r.selected ? .secondary : .primary)
                        }
                        TableColumn("住所") { r in
                            Text(r.address1 + r.address2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        TableColumn("状態") { r in
                            if let p = r.problem { Tag(p, .orange) }
                        }.width(90)
                    }
                }

                Divider()
                HStack(spacing: 10) {
                    Button { add() } label: { Label("宛先を追加", systemImage: "plus") }
                    Menu {
                        Button("Macの連絡先から取り込む…") { ui.showContacts = true }
                        Button("CSVファイルから取り込む…") { importCSV() }
                        Divider()
                        Button("CSVに書き出す (バックアップ)…") { exportCSV() }
                    } label: { Label("取り込み", systemImage: "square.and.arrow.down") }
                    .fixedSize()
                    Spacer()
                    Text("送る \(store.printTargets.count)枚 / 全\(store.recipients.count)件")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(10)
            }
            .frame(minWidth: 400, idealWidth: 440)

            Group {
                if let idx = store.recipients.firstIndex(where: { $0.id == ui.selection }) {
                    HStack(alignment: .top, spacing: 16) {
                        RecipientEditor(recipient: $store.recipients[idx], senders: store.senders, defaultSender: store.defaultSender, onDelete: { delete(idx) })
                            .frame(minWidth: 300, maxWidth: 380)
                        PostcardView(recipient: store.recipients[idx], sender: store.sender(for: store.recipients[idx]), settings: store.settings)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            .frame(width: 230)
                            .padding(.top, 16)
                    }
                    .padding(.trailing, 16)
                } else {
                    Text("宛先を選ぶと、ここで編集できます").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 580, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func add() {
        let r = Recipient()
        store.recipients.append(r); ui.selection = r.id; ui.search = ""
    }
    private func delete(_ idx: Int) {
        store.recipients.remove(at: idx)
        ui.selection = store.recipients.indices.contains(idx) ? store.recipients[idx].id : store.recipients.last?.id
    }
    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) ?? ""
        let new = CSVImporter.recipients(from: text)
        store.recipients.append(contentsOf: new)
        ui.selection = new.first?.id ?? ui.selection
    }
    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "年賀状住所録.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? CSVImporter.export(store.recipients).data(using: .utf8)?.write(to: url, options: .atomic)
    }
}

struct EmptyRecipients: View {
    @ObservedObject var ui: UIState
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.2.crop.square.stack").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("まず宛先を用意しましょう").font(.title3).bold()
            Text("Macの連絡先から取り込むのがいちばん簡単です。\n下の「宛先を追加」で1件ずつ入力もできます。")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("連絡先から取り込む…") { ui.showContacts = true }.controlSize(.large).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Tag: View {
    var text: String; var color: Color
    init(_ text: String, _ color: Color) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule()).foregroundStyle(color)
    }
}

struct RecipientEditor: View {
    @Binding var recipient: Recipient
    var senders: [Sender]
    var defaultSender: Sender
    var onDelete: () -> Void
    private let honorifics = ["様", "御中", "先生", "殿"]

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("姓", text: $recipient.lastName, prompt: Text("山田"))
                    TextField("名", text: $recipient.firstName, prompt: Text("太郎"))
                }
                ForEach(recipient.renmei.indices, id: \.self) { i in
                    HStack {
                        TextField("連名 \(i + 1)", text: $recipient.renmei[i], prompt: Text("名のみ (例: 花子)"))
                        Button { recipient.renmei.remove(at: i) } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
                if recipient.renmei.count < 5 {
                    Button { recipient.renmei.append("") } label: { Label("ご家族を連名で追加", systemImage: "person.badge.plus") }
                        .buttonStyle(.borderless)
                }
                Picker("敬称", selection: $recipient.honorific) {
                    ForEach(honorifics, id: \.self) { Text($0).tag($0) }
                    if !honorifics.contains(recipient.honorific) {
                        Text(recipient.honorific).tag(recipient.honorific)
                    }
                }
            } header: { Text("お名前") }

            Section {
                TextField("郵便番号", text: $recipient.postalCode, prompt: Text("1000001"))
                TextField("住所", text: $recipient.address1, prompt: Text("東京都千代田区千代田1-1"))
                TextField("建物名・部屋番号", text: $recipient.address2, prompt: Text("〇〇マンション101"))
            } header: { Text("ご住所") } footer: {
                Text("数字はそのまま入力してください。印刷時に漢数字（1→一）に変わります。").font(.caption)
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
                Toggle("今年は送る", isOn: $recipient.selected)
                Toggle("喪中（今年は送らない）", isOn: Binding(
                    get: { recipient.isMourning }, set: { recipient.mourning = $0 ? true : nil }))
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
                    ForEach(sender.wrappedValue.givenNames.indices, id: \.self) { j in
                        HStack {
                            TextField(j == 0 ? "名" : "連名 \(j)", text: sender.givenNames[j],
                                      prompt: Text(j == 0 ? "誠" : "名のみ"))
                            if j > 0 {
                                Button { sender.wrappedValue.givenNames.remove(at: j) } label: { Image(systemName: "minus.circle.fill") }
                                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button { sender.wrappedValue.givenNames.append("") } label: { Label("家族を連名で追加", systemImage: "person.badge.plus") }
                        .buttonStyle(.borderless)
                }
                Section("ご住所") {
                    TextField("郵便番号", text: sender.postalCode)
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
                PostcardView(recipient: store.recipients.first(where: { $0.id == ui.selection }) ?? store.recipients.first ?? .sample,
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
        HStack(alignment: .top, spacing: 24) {
            Form {
                Section {
                    LabeledContent("印刷する枚数") { Text("\(targets.count)枚").font(.title3.bold()).monospacedDigit() }
                    if mourning + off > 0 {
                        Text("喪中 \(mourning)件・送らない \(off)件 は除外しています").font(.caption).foregroundStyle(.secondary)
                    }
                    if problems > 0 {
                        Label("住所や郵便番号が未入力の宛先が \(problems)件 あります", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).font(.callout)
                    }
                }

                Section {
                    StepRow(n: 1, title: "普通紙で試し刷り", detail: "1枚目だけを印刷します。はがきに重ねて位置を確認してください。") {
                        Button("試し刷り") {
                            if let f = targets.first { Printer.print([f], senderFor: store.sender(for:), settings: store.settings) }
                        }.disabled(targets.isEmpty)
                    }
                    StepRow(n: 2, title: "ずれていたら補正", detail: "右にずれたら「横」を−に、下にずれたら「縦」を−にします。") { EmptyView() }
                    Stepper(value: $store.settings.offsetX, in: -10...10, step: 0.5) {
                        Text("横  \(store.settings.offsetX, specifier: "%+.1f") mm").monospacedDigit()
                    }
                    Stepper(value: $store.settings.offsetY, in: -10...10, step: 0.5) {
                        Text("縦  \(store.settings.offsetY, specifier: "%+.1f") mm").monospacedDigit()
                    }
                    StepRow(n: 3, title: "はがきをセットして本番印刷",
                            detail: "印刷画面で用紙サイズ「はがき」、拡大縮小「100%」を選んでください。") {
                        Button("\(targets.count)枚を印刷") { Printer.print(targets, senderFor: store.sender(for:), settings: store.settings) }
                            .buttonStyle(.borderedProminent).disabled(targets.isEmpty)
                    }
                } header: { Text("印刷の手順") }

                Section {
                    Button { Printer.exportPDF(targets, senderFor: store.sender(for:), settings: store.settings) } label: {
                        Label("PDFで保存（コンビニ印刷・確認用）", systemImage: "doc.richtext")
                    }.disabled(targets.isEmpty)
                }

                Section {
                    DisclosureGroup("文字と配置の設定") {
                        Picker("書体", selection: $store.settings.fontName) {
                            Text("ヒラギノ明朝").tag("Hiragino Mincho ProN")
                            Text("游明朝").tag("YuMincho")
                            Text("游教科書体").tag("YuKyokasho-Medium")
                            Text("ヒラギノ角ゴ").tag("Hiragino Sans")
                        }
                        Picker("連名の名の揃え方", selection: $store.settings.nameAlign) {
                            Text("頭揃え").tag(NameAlign.top)
                            Text("均等割付").tag(NameAlign.justify)
                        }
                        Picker("1文字の名", selection: $store.settings.singleCharPosition) {
                            Text("上に詰める").tag(SingleCharPosition.top)
                            Text("真ん中").tag(SingleCharPosition.center)
                        }
                        Toggle("プレビューに郵便番号枠を表示", isOn: $store.settings.showGuides)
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
                            .disabled(i == 0).keyboardShortcut(.leftArrow, modifiers: [])
                        Text("\(i + 1) / \(targets.count)  \(targets[i].displayName)").monospacedDigit().frame(minWidth: 180)
                        Button { ui.previewIndex = min(targets.count - 1, i + 1) } label: { Image(systemName: "chevron.right") }
                            .disabled(i >= targets.count - 1).keyboardShortcut(.rightArrow, modifiers: [])
                    }
                    Text("← → キーで1枚ずつ確認できます").font(.caption).foregroundStyle(.secondary)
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
