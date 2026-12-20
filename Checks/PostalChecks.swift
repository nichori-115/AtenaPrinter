import Foundation
#if os(Linux)
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
struct Binding<Value> {
    let get: () -> Value
    let set: (Value) -> Void
    var wrappedValue: Value {
        get { get() }
        nonmutating set { set(newValue) }
    }
}
#else
import SwiftUI
enum RecipientEditor { enum Field: Hashable { case postalCode } }
#endif

@main
struct PostalChecks {
    @MainActor static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("test.csv")
        let boundary = ISO8601DateFormatter().date(from: "2026-10-01T00:00:00+09:00")!
        precondition(ZipLookup.needsRefresh(saved: boundary - 1, now: boundary))
        precondition(!ZipLookup.needsRefresh(saved: boundary, now: boundary + 180 * 86400))
        precondition(ZipLookup.needsRefresh(saved: boundary, now: boundary + 365 * 86400))

        var rows = ""
        for code in 1000000..<1100000 {
            rows += "13101,\"100  \",\"\(code)\",a,b,c,\"東京都\",\"千代田区\",\"千代田（１丁目）\",0,0,0,0,0,0\r\n"
        }
        // One code covering several 町域 (flag in column 12), and one repeated without the flag.
        rows += "26104,\"604  \",\"6048000\",a,b,c,\"京都府\",\"京都市中京区\",\"一之船入町\",0,0,0,1,0,0\r\n"
        rows += "26104,\"604  \",\"6048000\",a,b,c,\"京都府\",\"京都市中京区\",\"樋之口町\",0,0,0,1,0,0\r\n"
        rows += "26104,\"604  \",\"6048001\",a,b,c,\"京都府\",\"京都市中京区\",\"上本能寺前町\",0,0,0,0,0,0\r\n"
        rows += "26104,\"604  \",\"6048001\",a,b,c,\"京都府\",\"京都市中京区\",\"下本能寺前町\",0,0,0,0,0,0\r\n"
        let data = Data(rows.utf8)
        let corrupt = Data("bad".utf8)
        try corrupt.write(to: url)
        var attempts = 0, waits = [Int]()
        let zip = ZipLookup(csvURL: url, fetch: {
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return data
        }, wait: { waits.append($0) })
        precondition(attempts == 0 && zip.lookup("1000001") == .unavailable)
        let task = zip.start()
        precondition(task == zip.start(force: true))
        await task.value
        precondition(attempts == 2 && waits == [5] && zip.state == .ready(100002))
        let hit = zip.lookup("１００－０００１")
        precondition(hit == .found("東京都千代田区千代田"))
        precondition(zip.lookup("100-0001") == hit && zip.lookup("100a0001") == .incomplete)
        precondition(zip.lookup("0000000") == .notFound)
        precondition(zip.lookup("6048000") == .found("京都府京都市中京区"))
        precondition(zip.lookup("6048001") == .found("京都府京都市中京区"))
        let editor = ZipFieldModel()
        var address = "入力済み"
        let binding = Binding(get: { address }, set: { address = $0 })
        editor.update(code: "1000001", match: hit, address: binding)
        precondition(address == "入力済み")
        address = ""
        editor.update(code: "1000001", match: hit, address: binding)
        precondition(address == "東京都千代田区千代田")

        waits = []
        var downloads = 0
        let refresh = ZipLookup(csvURL: url, fetch: {
            downloads += 1
            return corrupt
        }, wait: { waits.append($0) })
        await refresh.start().value
        precondition(downloads == 0 && refresh.isReady)
        let old = Date(timeIntervalSinceReferenceDate: 0)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        await refresh.start().value
        guard case .failed = refresh.state else { fatalError("Accepted corrupt refresh") }
        precondition(downloads == 4 && waits == [5, 30, 180])
        let saved = try Data(contentsOf: url)
        precondition(saved == data && refresh.lookup("1000001") == hit)
        let cancelled = refresh.start(force: true)
        refresh.cancel()
        await cancelled.value
        precondition(downloads == 4 && refresh.state == .ready(100002))
        print("Offline postal checks passed")

        if CommandLine.arguments.contains("--live") {
            let live = try await ZipLookup.downloadCSV()
            let table = try ZipLookup.parse(live)
            precondition(table["1000001"] == "東京都千代田区千代田")
            print("Japan Post: \(table.count) distinct postal codes")
        }
    }
}
