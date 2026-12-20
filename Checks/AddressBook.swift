import Foundation

@main
enum AddressBookChecks {
    @MainActor static func main() throws {
        let decoder = JSONDecoder()
        let legacyNames = Data(#"{"givenNames":["太郎","花子","花子"]}"#.utf8)
        var sender = try decoder.decode(Sender.self, from: legacyNames)
        let removed = sender.givenNames[1].id
        let kept = sender.givenNames[2].id
        precondition(removed != kept)
        sender.givenNames.removeAll { $0.id == removed }
        sender.givenNames[textFor: removed] = "遅延入力"
        precondition(sender.givenNames[textFor: removed].isEmpty)
        precondition(sender.givenNames[textFor: kept] == "花子")
        sender.givenNames[textFor: kept] = "次郎"
        let encoded = try JSONEncoder().encode(sender.givenNames)
        let strings = try decoder.decode([String].self, from: encoded)
        precondition(strings == ["太郎", "次郎"])
        let decoded = try decoder.decode(Recipient.self, from: JSONEncoder().encode(Recipient.sample))
        precondition(decoded.givenNames == Recipient.sample.givenNames)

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

        let sample = try String(contentsOfFile: "sample.csv", encoding: .utf8)
        let sampleRows = try CSVImporter.recipients(from: sample, senders: []).recipients
        precondition(sampleRows.count == 2)
        precondition(sampleRows[0].lastName == "佐々木" && sampleRows[0].firstName == "健太郎")
        precondition(sampleRows[0].givenNames == ["健太郎", "由美", "翔"])
        precondition(sampleRows[1].lastName == "田中" && sampleRows[1].postalCode == "5300001")

        let foreign = "名前,郵便番号,住所\n山田 太郎,1000001,東京都千代田区千代田1-1\n佐藤　花子,5300001,大阪市北区梅田3-1-1"
        let foreignTable = CSVImporter.table(from: foreign)
        precondition(foreignTable.headers == ["名前", "郵便番号", "住所"] && foreignTable.rows.count == 2)
        let guessed = CSVImporter.guessMap(headers: foreignTable.headers)
        precondition(guessed.fullName == 0 && guessed.postalCode == 1 && guessed.address1 == 2)
        precondition(guessed.lastName == nil && guessed.firstName == nil)
        let mapped = try CSVImporter.recipients(from: foreign, senders: [], kind: .columns(guessed)).recipients
        precondition(mapped.count == 2)
        precondition(mapped[0].lastName == "山田" && mapped[0].firstName == "太郎")
        precondition(mapped[0].postalCode == "1000001" && mapped[0].address1 == "東京都千代田区千代田1-1")
        precondition(mapped[1].lastName == "佐藤" && mapped[1].firstName == "花子")
        let unmapped = try CSVImporter.recipients(from: foreign, senders: []).recipients
        precondition(unmapped[0].lastName.isEmpty && unmapped[0].firstName.isEmpty)
        precondition(unmapped[0].address1 == "東京都千代田区千代田1-1")

        var nameOnly = CSVColumnMap()
        nameOnly.fullName = 0
        let split = try CSVImporter.recipients(from: "氏名\n山田", senders: [], kind: .columns(nameOnly)).recipients
        precondition(split[0].lastName == "山田" && split[0].firstName.isEmpty)
        var named = CSVColumnMap()
        named.lastName = 0; named.firstName = 1; named.fullName = 2
        let namedRows = try CSVImporter.recipients(
            from: "姓,名,氏名\n鈴木,一郎,山田 太郎", senders: [], kind: .columns(named)
        ).recipients
        precondition(namedRows[0].lastName == "鈴木" && namedRows[0].firstName == "一郎")

        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("atena-address-book-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: storeURL) }
        let store = Store(fileURL: storeURL)
        let first = Recipient(lastName: "甲")
        let second = Recipient(lastName: "乙")
        let third = Recipient(lastName: "丙")
        store.recipients = [first, second, third]
        store.removeRecipients([first.id, third.id])
        precondition(store.recipients.map(\.id) == [second.id])
        store.removeRecipients([second.id])
        precondition(store.recipients.isEmpty)
        store.recipients = [first, second]
        store.clearRecipients()
        precondition(store.recipients.isEmpty)

        print("Address book checks passed")
    }
}
