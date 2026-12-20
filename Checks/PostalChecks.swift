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
        for code in 1200000..<1300000 {
            rows += "99999,\"123  \",\"\(code)\",a,b,c,\"架空県\",\"見本市\",\"見本町（１丁目）\",0,0,0,0,0,0\r\n"
        }
        // One code covering several 町域 (flag in column 12), and one repeated without the flag.
        rows += "99998,\"234  \",\"2345678\",a,b,c,\"架空府\",\"見本市架空区\",\"見本一町\",0,0,0,1,0,0\r\n"
        rows += "99998,\"234  \",\"2345678\",a,b,c,\"架空府\",\"見本市架空区\",\"見本二町\",0,0,0,1,0,0\r\n"
        rows += "99998,\"234  \",\"2345679\",a,b,c,\"架空府\",\"見本市架空区\",\"見本三町\",0,0,0,0,0,0\r\n"
        rows += "99998,\"234  \",\"2345679\",a,b,c,\"架空府\",\"見本市架空区\",\"見本四町\",0,0,0,0,0,0\r\n"
        let data = Data(rows.utf8)
        let corrupt = Data("bad".utf8)
        try corrupt.write(to: url)
        var attempts = 0, waits = [Int]()
        let zip = ZipLookup(csvURL: url, fetch: {
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return data
        }, wait: { waits.append($0) })
        precondition(attempts == 0 && zip.lookup("1234567") == .unavailable)
        let task = zip.start()
        precondition(task == zip.start(force: true))
        await task.value
        precondition(attempts == 2 && waits == [5] && zip.state == .ready(100002))
        let hit = zip.lookup("１２３－４５６７")
        precondition(hit == .found("架空県見本市見本町"))
        precondition(zip.lookup("123-4567") == hit && zip.lookup("123a4567") == .incomplete)
        precondition(zip.lookup("0000000") == .notFound)
        precondition(zip.lookup("2345678") == .found("架空府見本市架空区"))
        precondition(zip.lookup("2345679") == .found("架空府見本市架空区"))
        let editor = ZipFieldModel()
        var address = "入力済み"
        let binding = Binding(get: { address }, set: { address = $0 })
        editor.update(code: "1234567", match: hit, address: binding)
        precondition(address == "入力済み")
        address = ""
        editor.update(code: "1234567", match: hit, address: binding)
        precondition(address == "架空県見本市見本町")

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
        precondition(saved == data && refresh.lookup("1234567") == hit)
        let cancelled = refresh.start(force: true)
        refresh.cancel()
        await cancelled.value
        precondition(downloads == 4 && refresh.state == .ready(100002))
        print("Offline postal checks passed")

        if CommandLine.arguments.contains("--live") {
            let live = try await ZipLookup.downloadCSV()
            let table = try ZipLookup.parse(live)
            precondition(table.count > 100_000 && table.values.allSatisfy { !$0.isEmpty })
            print("Japan Post: \(table.count) distinct postal codes")
        }
    }
}
