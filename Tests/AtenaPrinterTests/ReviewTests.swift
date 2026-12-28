import XCTest
@testable import AtenaPrinter

final class ReviewTests: XCTestCase {
    func testDisplayedTestCard() {
        let rows = [Recipient.sample, Recipient(lastName: "林")]
        XCTAssertEqual(rows.preview(at: 1), rows.last)
        XCTAssertEqual(rows.preview(at: 90), rows.last)
        XCTAssertNil([Recipient]().preview(at: 0))
    }

    func testDuplicateCandidates() {
        let original = Recipient.sample
        var copy = original.duplicated()
        copy.address1 += "　"
        let repeatRow = copy.duplicated()
        var other = copy.duplicated()
        other.address2 = "101"
        XCTAssertEqual([copy, other].duplicates(comparedTo: [original]), [copy])
        XCTAssertEqual([copy, repeatRow, other].duplicates(comparedTo: []), [repeatRow])
    }

    func testYearHistory() throws {
        var row = try JSONDecoder().decode(Recipient.self, from: JSONEncoder().encode(Recipient.sample))
        XCTAssertNil(row.sentYears)
        row.sentYears = [2027]
        row.receivedYears = [2026]
        let saved = try JSONDecoder().decode(Recipient.self, from: JSONEncoder().encode(row))
        XCTAssertEqual(saved.sentYears, row.sentYears)
        XCTAssertEqual(saved.receivedYears, row.receivedYears)
        XCTAssertNil(row.duplicated().sentYears)
    }

    @MainActor func testUndoAndBackup() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(fileURL: file)
        defer {
            store.saveNow()
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: store.recoveryURL)
        }
        let undo = UndoManager()
        let original = [Recipient.sample, Recipient(lastName: "林")]
        store.recipients = original
        XCTAssertTrue(store.deleteSafely([original[0].id], undo: undo))
        let restored = Store(fileURL: store.recoveryURL).recipients
        XCTAssertEqual(restored.map(\.id), original.map(\.id))
        XCTAssertEqual(restored.map(\.displayName), original.map(\.displayName))
        undo.undo()
        XCTAssertEqual(store.recipients, original)
        XCTAssertTrue(store.appendSafely([Recipient(lastName: "新")], undo: undo))
        undo.undo()
        XCTAssertEqual(store.recipients, original)
    }
}
