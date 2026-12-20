import AppKit

@main
enum SaveChecks {
    @MainActor static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let store = Store(fileURL: url)
        store.recipients = [Recipient(lastName: "山")]
        try await Task.sleep(for: .milliseconds(300))
        store.recipients[0].lastName = "山田"
        store.senders.append(Sender(label: "個人"))
        store.defaultSenderID = store.senders.last!.id
        store.settings.offsetX = 1.5
        store.settings.addressDigits = .tatechuyoko
        try await Task.sleep(for: .milliseconds(300))
        precondition(!FileManager.default.fileExists(atPath: url.path), "An earlier timer wrote mid-edit")
        try await Task.sleep(for: .milliseconds(400))
        let loaded = Store(fileURL: url)
        precondition(loaded.recipients.count == 1 && loaded.recipients[0].id == store.recipients[0].id)
        precondition(loaded.recipients[0].lastName == "山田")
        precondition(loaded.defaultSender.label == "個人" && loaded.settings.offsetX == 1.5 && loaded.settings.addressDigits == .tatechuyoko)

        store.recipients[0].address1 = "東京都"
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        precondition(Store(fileURL: url).recipients[0].address1 == "東京都")
        store.recipients[0].address1 = "東京都千代田区"
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        precondition(Store(fileURL: url).recipients[0].address1 == "東京都千代田区")

        let marker = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: marker], ofItemAtPath: url.path)
        try await Task.sleep(for: .milliseconds(650))
        let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        precondition(modified == marker, "A cancelled timer wrote a second snapshot")

        // Move storage location check
        let movedURL = url.deletingLastPathComponent().appendingPathComponent("moved-data.json")
        defer { try? FileManager.default.removeItem(at: movedURL) }
        try store.moveStorageLocation(to: movedURL, removeOldFile: true)
        precondition(!FileManager.default.fileExists(atPath: url.path), "Old file should have been removed")
        let movedLoaded = Store(fileURL: movedURL)
        precondition(movedLoaded.accessState == .ready && movedLoaded.recipients.count == 1)
        precondition(movedLoaded.recipients[0].lastName == "山田" && movedLoaded.recipients[0].address1 == "東京都千代田区")

        // Unreadable file safety check
        let badURL = url.deletingLastPathComponent().appendingPathComponent("bad-data.json")
        defer { try? FileManager.default.removeItem(at: badURL) }
        let badBytes = Data("not-json".utf8)
        try badBytes.write(to: badURL)
        let badStore = Store(fileURL: badURL)
        if case .unreadableFile = badStore.accessState {
            // expected
        } else {
            fatalError("Expected unreadableFile state")
        }
        badStore.recipients = [Recipient(lastName: "上書きテスト")]
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        try await Task.sleep(for: .milliseconds(650))
        let afterBadBytes = try Data(contentsOf: badURL)
        precondition(afterBadBytes == badBytes, "Unreadable file must not be overwritten")

        print("Debounce, synchronous lifecycle, move location and unreadable-file safety checks passed")
    }
}
