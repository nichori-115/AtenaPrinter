import Foundation

@main
enum AddressBookChecks {
    static func main() throws {
        let label = "仕事, \"本社\""
        let original = Sender(label: label)
        let restored = Sender(label: label)
        var card = Recipient.sample
        card.address2 = "東京ビル\n3階"
        card.isMourning = true
        card.senderID = original.id
        let skipped = Recipient(lastName: "佐藤", selected: false)
        let csv = try CSVImporter.export([card, skipped], senders: [original])
        let (rows, missing) = try CSVImporter.recipients(from: csv, senders: [restored])
        precondition(missing.isEmpty && rows.count == 2)
        precondition(rows[0].isMourning && rows[0].selected && !rows[0].isSending)
        precondition(rows[0].senderID == restored.id && rows[0].address2 == card.address2)
        precondition(rows[0].givenNames == card.givenNames)
        precondition(!rows[1].isMourning && !rows[1].selected && rows[1].senderID == nil)
        let unknown = try CSVImporter.recipients(from: csv, senders: [])
        precondition(unknown.unresolved == [label])
        let ambiguous = try CSVImporter.recipients(from: csv, senders: [original, restored])
        precondition(ambiguous.unresolved == [label] && ambiguous.recipients[0].senderID == nil)
        do {
            _ = try CSVImporter.export([card], senders: [original, restored])
            preconditionFailure("Ambiguous backup")
        } catch CSVImporter.CSVError.ambiguousSender {}

        let legacy = try CSVImporter.recipients(from: "姓,名,連名\n山田,太郎,花子・次郎", senders: [])
        let row = legacy.recipients[0]
        precondition(row.isSending && !row.isMourning && row.senderID == nil)
        precondition(row.givenNames == ["太郎", "花子", "次郎"])
        do {
            _ = try CSVImporter.recipients(from: "姓,喪中\n山田,?", senders: [])
            preconditionFailure("Unrecognized mourning flag")
        } catch CSVImporter.CSVError.invalidFlag {}
        print("Address book checks passed")
    }
}
