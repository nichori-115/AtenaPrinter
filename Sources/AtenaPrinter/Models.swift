import Foundation
import SwiftUI

struct Recipient: Identifiable, Codable, Hashable {
    var id = UUID()
    var postalCode = ""
    var address1 = ""
    var address2 = ""
    var lastName = ""
    var firstName = ""
    /// 連名: additional given names sharing the same surname.
    var renmei: [String] = []
    var honorific = "様"
    var selected = true
    /// 喪中 (nil = false; optional so older saved data still decodes)
    var mourning: Bool? = nil
    /// 差出人パターン (nil = 既定)
    var senderID: UUID? = nil

    var isMourning: Bool { mourning ?? false }
    /// Short warning shown in the list when something needed for printing is missing.
    var problem: String? {
        if lastName.isEmpty && firstName.isEmpty { return "名前なし" }
        if address1.isEmpty { return "住所なし" }
        if postalCode.filter(\.isNumber).count != 7 { return "〒要確認" }
        return nil
    }
    static let sample = Recipient(postalCode: "1000001", address1: "東京都千代田区千代田1-1",
                                  lastName: "山田", firstName: "太郎", renmei: ["花子"])

    /// All given names in order (main person first), empty ones removed.
    var givenNames: [String] {
        ([firstName] + renmei).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var displayName: String {
        let extra = renmei.filter { !$0.isEmpty }
        return "\(lastName) \(firstName)" + (extra.isEmpty ? "" : "・" + extra.joined(separator: "・"))
    }
}

struct Sender: Identifiable, Codable, Hashable {
    var id = UUID()
    /// パターン名 (例: 家族, 個人, 仕事)
    var label = "家族"
    var enabled = true
    var postalCode = ""
    var address1 = ""
    var address2 = ""
    var lastName = ""
    var givenNames: [String] = [""]
}

extension Sender {
    // Tolerant decoding (older versions had no id/label).
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? "家族"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        postalCode = try c.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        address1 = try c.decodeIfPresent(String.self, forKey: .address1) ?? ""
        address2 = try c.decodeIfPresent(String.self, forKey: .address2) ?? ""
        lastName = try c.decodeIfPresent(String.self, forKey: .lastName) ?? ""
        givenNames = try c.decodeIfPresent([String].self, forKey: .givenNames) ?? [""]
    }
}

struct PrintSettings: Codable, Hashable {
    /// Printer offset in millimetres (positive = right / down).
    var offsetX: Double = 0
    var offsetY: Double = 0
    var fontName = "Hiragino Mincho ProN"
    var showGuides = true
    var nameAlign: NameAlign = .justify
    var singleCharPosition: SingleCharPosition = .center

    init() {}
    // Tolerant decoding so settings saved by older versions still load.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        offsetX = try c.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0
        offsetY = try c.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? "Hiragino Mincho ProN"
        showGuides = try c.decodeIfPresent(Bool.self, forKey: .showGuides) ?? true
        nameAlign = try c.decodeIfPresent(NameAlign.self, forKey: .nameAlign) ?? .justify
        singleCharPosition = try c.decodeIfPresent(SingleCharPosition.self, forKey: .singleCharPosition) ?? .center
    }
}

/// 連名で長さの違う名の揃え方
enum NameAlign: String, Codable, CaseIterable {
    case top       // 頭揃え
    case justify   // 均等割付 (上端・下端とも揃える)
}
/// 1文字の名の位置
enum SingleCharPosition: String, Codable, CaseIterable {
    case top, center
}

@MainActor
final class Store: ObservableObject {
    @Published var recipients: [Recipient] = [] { didSet { save() } }
    /// 差出人パターン (例: 家族 / 自分だけ / 実家)
    @Published var senders: [Sender] = [Sender()] { didSet { save() } }
    @Published var defaultSenderID: UUID? { didSet { save() } }

    var defaultSender: Sender { senders.first { $0.id == defaultSenderID } ?? senders.first ?? Sender() }
    /// The sender printed on a recipient's card: its chosen pattern, else the default.
    func sender(for r: Recipient) -> Sender {
        if let id = r.senderID, let s = senders.first(where: { $0.id == id }) { return s }
        return defaultSender
    }
    func senderBinding(_ id: UUID?) -> Binding<Sender> {
        Binding(get: { [unowned self] in self.senders.first { $0.id == id } ?? self.defaultSender },
                set: { [unowned self] v in
                    if let i = self.senders.firstIndex(where: { $0.id == id }) { self.senders[i] = v }
                })
    }
    @Published var settings = PrintSettings() { didSet { save() } }

    private struct Snapshot: Codable {
        var recipients: [Recipient]
        var sender: Sender?          // legacy (single sender)
        var senders: [Sender]?
        var defaultSenderID: UUID?
        var settings: PrintSettings
    }

    private var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AtenaPrinter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data.json")
    }
    private var loading = false

    init() {
        loading = true
        if let data = try? Data(contentsOf: url),
           let s = try? JSONDecoder().decode(Snapshot.self, from: data) {
            recipients = s.recipients; settings = s.settings
            senders = s.senders ?? [s.sender ?? Sender()]
            if senders.isEmpty { senders = [Sender()] }
            defaultSenderID = s.defaultSenderID
        } else {
            recipients = [Recipient(postalCode: "1000001", address1: "東京都千代田区千代田1-1",
                                    address2: "サンプルマンション101", lastName: "山田",
                                    firstName: "太郎", renmei: ["花子", "一郎"])]
        }
        if !senders.contains(where: { $0.id == defaultSenderID }) { defaultSenderID = senders.first?.id }
        loading = false
    }

    /// Cards to print: checked and not 喪中.
    var printTargets: [Recipient] { recipients.filter { $0.selected && !$0.isMourning } }

    /// Binding to one field of a recipient by id (for Table cells).
    func binding<T>(_ id: Recipient.ID, _ kp: WritableKeyPath<Recipient, T>) -> Binding<T> {
        Binding(get: { [unowned self] in
            self.recipients.first { $0.id == id }?[keyPath: kp] ?? Recipient()[keyPath: kp]
        }, set: { [unowned self] v in
            if let i = self.recipients.firstIndex(where: { $0.id == id }) { self.recipients[i][keyPath: kp] = v }
        })
    }

    private func save() {
        guard !loading else { return }
        let s = Snapshot(recipients: recipients, sender: nil, senders: senders, defaultSenderID: defaultSenderID, settings: settings)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
    }
}
