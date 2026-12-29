import Foundation

/// IDs belong to the editing session. On disk a list of names is still an array of strings.
struct GivenName: Identifiable, Codable, Hashable {
    let id = UUID()
    var text: String

    init(_ text: String = "") { self.text = text }
    init(from decoder: Decoder) throws {
        text = try decoder.singleValueContainer().decode(String.self)
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension Array where Element == GivenName {
    // A field may send one last edit after its row was removed.
    subscript(textFor id: UUID) -> String {
        get { first { $0.id == id }?.text ?? "" }
        set {
            if let index = firstIndex(where: { $0.id == id }) { self[index].text = newValue }
        }
    }
}

struct Recipient: Identifiable, Codable, Hashable {
    var id = UUID()
    var postalCode = ""
    var address1 = ""
    var address2 = ""
    var lastName = ""
    var firstName = ""
    /// 連名: additional given names sharing the same surname.
    var renmei: [GivenName] = []
    var honorific = "様"
    var sentYears: Set<Int>?
    var receivedYears: Set<Int>?
    var selected = true
    /// 喪中 (nil = false; optional so older saved data still decodes)
    var mourning: Bool? = nil
    /// 差出人パターン (nil = 既定)
    var senderID: UUID? = nil

    var isMourning: Bool {
        get { mourning ?? false }
        set { mourning = newValue ? true : nil }
    }

    // Keep the previous sending preference while temporarily excluding a household.
    var isSending: Bool {
        get { selected && !isMourning }
        set { if !isMourning { selected = newValue } }
    }
    /// Short warning shown in the list when something needed for printing is missing.
    var problem: String? {
        if (lastName + firstName).allSatisfy(\.isWhitespace) { return "名前なし" }
        if address1.allSatisfy(\.isWhitespace) { return "住所なし" }
        if postalCode.filter(\.isNumber).count != 7 { return "〒要確認" }
        return nil
    }
    static let sample = Recipient(postalCode: "1234567", address1: "架空県見本市サンプル町1-2-3",
                                  lastName: "山田", firstName: "太郎", renmei: [GivenName("花子")])

    /// All given names in order (main person first), empty ones removed.
    var givenNames: [String] {
        ([firstName] + renmei.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var displayName: String {
        let extra = renmei.map(\.text).filter { !$0.isEmpty }
        return "\(lastName) \(firstName)" + (extra.isEmpty ? "" : "・" + extra.joined(separator: "・"))
    }
    var isBlank: Bool {
        lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && address1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && address2.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && postalCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && renmei.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    func duplicated() -> Recipient {
        var copy = self
        copy.id = UUID()
        copy.sentYears = nil
        copy.receivedYears = nil
        copy.renmei = renmei.map { GivenName($0.text) }
        return copy
    }
}

enum RecipientFilter: String, CaseIterable {
    case all = "すべて"
    case sending = "送る"
    case mourning = "喪中"
    case needsReview = "要確認"

    func includes(_ recipient: Recipient) -> Bool {
        switch self {
        case .all: true
        case .sending: recipient.isSending
        case .mourning: recipient.isMourning
        case .needsReview: recipient.problem != nil
        }
    }

    func rows(in recipients: [Recipient], search: String, editing: Recipient.ID? = nil) -> [Recipient] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return recipients.filter { r in
            // Completing a missing field must not remove its editor mid-keystroke.
            if r.id == editing { return true }
            return includes(r) && (query.isEmpty ||
                (r.displayName + r.address1 + r.address2 + r.postalCode).localizedStandardContains(query))
        }
    }
}

enum RecipientBatchAction: String, CaseIterable {
    case send = "今年は送る"
    case skip = "今年は送らない"
    case markMourning = "喪中にする"
    case clearMourning = "喪中を解除"

    func apply(to ids: Set<Recipient.ID>, in recipients: inout [Recipient]) {
        for i in recipients.indices where ids.contains(recipients[i].id) {
            switch self {
            case .send: recipients[i].isSending = true
            case .skip: recipients[i].isSending = false
            case .markMourning: recipients[i].isMourning = true
            case .clearMourning: recipients[i].isMourning = false
            }
        }
    }
}

extension Array where Element == Recipient {
    /// The next (+1) or previous (-1) card. A person outside this list, such as someone not being
    /// sent a card, steps to the nearest listed person in address-book order.
    func neighbor(of id: Recipient.ID, step: Int, in book: [Recipient]) -> Recipient? {
        if let index = firstIndex(where: { $0.id == id }) {
            return indices.contains(index + step) ? self[index + step] : nil
        }
        guard let place = book.firstIndex(where: { $0.id == id }) else { return first }
        let side = step > 0 ? book[(place + 1)...] : book[..<place]
        let ids = Set(side.map(\.id))
        return step > 0 ? first { ids.contains($0.id) } : last { ids.contains($0.id) }
    }

    func duplicates(comparedTo existing: [Recipient]) -> [Recipient] {
        func key(_ row: Recipient) -> [String]? {
            let fields = [row.displayName, row.address1, row.address2].map {
                $0.filter { !$0.isWhitespace }
            }
            return fields[0].isEmpty || fields[1].isEmpty ? nil : fields
        }
        var seen = Set(existing.compactMap(key))
        return filter { row in
            guard let value = key(row) else { return false }
            return !seen.insert(value).inserted
        }
    }
}
