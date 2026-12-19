import Foundation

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
