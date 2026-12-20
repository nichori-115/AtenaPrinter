import XCTest
@testable import AtenaPrinter

final class RecipientTests: XCTestCase {
    func testFiltersCombineWithSearchWithoutChangingPrintTargets() {
        let family = Recipient.sample
        let mourning = Recipient(lastName: "山田", mourning: true)
        let skipped = Recipient(lastName: "佐藤", selected: false)
        let rows = [family, mourning, skipped]
        XCTAssertEqual(RecipientFilter.all.rows(in: rows, search: " 花子 "), [family])
        XCTAssertEqual(RecipientFilter.all.rows(in: rows, search: "千代田"), [family])
        XCTAssertEqual(RecipientFilter.sending.rows(in: rows, search: "1000001"), [family])
        XCTAssertEqual(RecipientFilter.mourning.rows(in: rows, search: "山田"), [mourning])
        XCTAssertEqual(RecipientFilter.needsReview.rows(in: rows, search: ""), [mourning, skipped])
        XCTAssertTrue(RecipientFilter.sending.rows(in: rows, search: "佐藤").isEmpty)
        XCTAssertEqual(rows.filter(\.isSending), [family])
    }

    func testFilteredEditorStaysVisibleUntilTypingEnds() {
        var row = Recipient(postalCode: "1000001", lastName: "山田")
        let other = Recipient.sample
        let filter = RecipientFilter.needsReview
        XCTAssertEqual(filter.rows(in: [other, row], search: ""), [row])
        row.address1 = "東"
        XCTAssertEqual(filter.rows(in: [other, row], search: "", editing: row.id), [row])
        row.address1 = "東京都千代田区"
        XCTAssertTrue(filter.rows(in: [other, row], search: "").isEmpty)
    }

    func testBulkSendDoesNotOverrideMourningOrEditUnselectedRows() {
        var rows = [Recipient(selected: false), Recipient(selected: false, mourning: true),
                    Recipient(selected: false)]
        let ids = Set(rows.prefix(2).map(\.id))
        RecipientBatchAction.send.apply(to: ids, in: &rows)
        XCTAssertEqual(rows.map(\.isSending), [true, false, false])
        XCTAssertTrue(rows[1].isMourning)
        RecipientBatchAction.clearMourning.apply(to: ids, in: &rows)
        XCTAssertFalse(rows[1].isSending)
        RecipientBatchAction.skip.apply(to: ids, in: &rows)
        XCTAssertFalse(rows.contains(where: \.isSending))
    }

    func testMourningRestoresPreviousPreferenceAfterReload() throws {
        var rows = [Recipient(), Recipient(selected: false), Recipient()]
        let ids = Set(rows.prefix(2).map(\.id))
        RecipientBatchAction.markMourning.apply(to: ids, in: &rows)
        XCTAssertEqual(rows.map(\.isSending), [false, false, true])
        rows = try JSONDecoder().decode([Recipient].self, from: JSONEncoder().encode(rows))
        RecipientBatchAction.skip.apply(to: ids, in: &rows)
        RecipientBatchAction.clearMourning.apply(to: ids, in: &rows)
        XCTAssertEqual(rows.map(\.isSending), [true, false, true])
    }

    func testBlankDetectionAndDuplication() {
        let blank = Recipient()
        XCTAssertTrue(blank.isBlank)
        let filled = Recipient.sample
        XCTAssertFalse(filled.isBlank)

        let copy = filled.duplicated()
        XCTAssertNotEqual(copy.id, filled.id)
        XCTAssertEqual(copy.displayName, filled.displayName)
        XCTAssertEqual(copy.address1, filled.address1)
        XCTAssertNotEqual(copy.renmei.first?.id, filled.renmei.first?.id)
    }
}
