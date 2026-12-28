import XCTest
@testable import AtenaPrinter

final class ReviewTests: XCTestCase {
    func testSteppingThroughCards() {
        let book = ["林", "森", "原"].map { Recipient(lastName: $0) }
        XCTAssertEqual(book.neighbor(of: book[0].id, step: 1, in: book), book[1])
        XCTAssertNil(book.neighbor(of: book[0].id, step: -1, in: book))
        XCTAssertNil(book.neighbor(of: book[2].id, step: 1, in: book))
        // 森 is not being printed: step to the people on either side.
        let targets = [book[0], book[2]]
        XCTAssertEqual(targets.neighbor(of: book[1].id, step: -1, in: book), book[0])
        XCTAssertEqual(targets.neighbor(of: book[1].id, step: 1, in: book), book[2])
        XCTAssertNil([Recipient]().neighbor(of: book[1].id, step: 1, in: book))
    }

    @MainActor func testSamePersonAcrossTabs() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(fileURL: file)
        defer { store.saveNow(); try? FileManager.default.removeItem(at: file) }
        var skipped = Recipient(lastName: "森")
        skipped.isSending = false
        store.recipients = [Recipient(lastName: "林"), skipped, Recipient(lastName: "原")]
        let ids = store.recipients.map(\.id)
        let ui = UIState()
        ui.listChanged(ids)
        XCTAssertEqual(ui.current(in: store)?.id, ids[0])

        ui.selection = [ids[1]]
        ui.selectionChanged()
        ui.zoom = 1.5
        for step in [Step.sender, .print, .recipients] {
            ui.step = step
            XCTAssertEqual(ui.current(in: store)?.id, ids[1])
            XCTAssertEqual(ui.zoom, 1.5)
        }

        // Turning cards in Print carries back to the list, even past its filter.
        ui.search = "森"
        ui.listChanged([ids[1]])
        ui.step = .print
        ui.currentID = ids[2]
        ui.step = .recipients
        XCTAssertEqual(ui.selection, [ids[2]])
        XCTAssertEqual(ui.search, "")

        // A group selection survives a visit to Print.
        ui.listChanged(ids)
        ui.selection = [ids[0], ids[2]]
        ui.selectionChanged()
        ui.step = .print
        ui.step = .recipients
        XCTAssertEqual(ui.selection, [ids[0], ids[2]])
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
