import Foundation
import SwiftUI

/// 郵便番号 → 住所 lookup, offline.
///
/// Uses Japan Post's public data (utf_ken_all.zip, UTF-8, one line per record).
/// Only the full national file is downloaded. No lookup sends a request.
@MainActor
final class ZipLookup: ObservableObject {
    static let shared = ZipLookup(csvURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AtenaPrinter/utf_ken_all.csv"))
    nonisolated static let sourceURL = URL(string: "https://www.post.japanpost.jp/service/search/zipcode/download/utf/zip/utf_ken_all.zip")!

    enum State: Equatable { case missing, downloading, loading, ready(Int), failed(String) }
    @Published private(set) var state: State = .missing
    private var table: [String: String] = [:]

    private let csvURL: URL
    private let fetch: () async throws -> Data
    private let wait: (Int) async throws -> Void
    private var work: Task<Void, Never>?
    var isReady: Bool { !table.isEmpty }

    init(csvURL: URL, fetch: @escaping () async throws -> Data = ZipLookup.downloadCSV,
         wait: @escaping (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.csvURL = csvURL
        self.fetch = fetch
        self.wait = wait
    }

    enum Match: Equatable { case incomplete, unavailable, notFound, found(String) }

    func lookup(_ code: String) -> Match {
        let digits = code.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? code
        let key = digits.filter { !"〒-−ー ".contains($0) }
        guard key.utf8.count == 7, key.utf8.allSatisfy({ (48...57).contains($0) }) else { return .incomplete }
        guard !table.isEmpty else { return .unavailable }
        return table[key].map(Match.found) ?? .notFound
    }

    /// Each season starts October 1 in Japan, including launches after New Year.
    nonisolated static func needsRefresh(saved: Date, now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func season(_ date: Date) -> Int {
            calendar.component(.year, from: date) - (calendar.component(.month, from: date) < 10 ? 1 : 0)
        }
        return saved > now || season(saved) != season(now)
    }

    @discardableResult
    func start(force: Bool = false) -> Task<Void, Never> {
        if let work { return work }
        let task = Task {
            defer { work = nil }
            if !isReady {
                state = .loading
                if let cached = try? await Self.load(csvURL) { table = cached }
            }
            if !force, isReady,
               let saved = try? csvURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               !Self.needsRefresh(saved: saved, now: Date()) {
                state = .ready(table.count)
                return
            }
            state = .downloading
            for delay in [0, 5, 30, 180] {
                do {
                    try Task.checkCancellation()
                    if delay > 0 { try await wait(delay) }
                    let data = try await fetch()
                    table = try await Self.install(data, at: csvURL)
                    state = .ready(table.count)
                    return
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        state = isReady ? .ready(table.count) : .missing
                        return
                    }
                }
            }
            state = .failed(isReady ? "更新に失敗しました。取得済みのデータを使用します。" : "取得に失敗しました。")
        }
        work = task
        return task
    }

    func cancel() { work?.cancel() }

    nonisolated static func downloadCSV() async throws -> Data {
        let (zip, response) = try await URLSession.shared.download(from: sourceURL)
        defer { try? FileManager.default.removeItem(at: zip) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", zip.path, "utf_ken_all.csv"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let reader = pipe.fileHandleForReading
        defer { try? reader.close() }
        var data = Data()
        while let chunk = try reader.read(upToCount: 65536), !chunk.isEmpty {
            try Task.checkCancellation()
            data.append(chunk)
            guard data.count <= 40_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    nonisolated private static func load(_ url: URL) async throws -> [String: String] {
        try parse(Data(contentsOf: url))
    }

    nonisolated private static func install(_ data: Data, at url: URL) async throws -> [String: String] {
        let parsed = try parse(data)
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return parsed
    }

    /// Parse KEN_ALL (UTF-8 edition). Columns: 0 団体コード, 2 郵便番号, 6 都道府県, 7 市区町村, 8 町域,
    /// 12 一つの郵便番号で二以上の町域を表す場合の表示 (1 = this code covers several 町域).
    ///
    /// A code that covers several 町域 maps to 都道府県＋市区町村 only, so the app never fills in
    /// one town out of several and prints a wrong address. The user types the town themselves.
    nonisolated static func parse(_ data: Data) throws -> [String: String] {
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        var t: [String: String] = [:]
        t.reserveCapacity(130_000)
        for line in text.split(whereSeparator: \.isNewline) {
            try Task.checkCancellation()
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 15 else { throw CocoaError(.fileReadCorruptFile) }
            func field(_ i: Int) -> String { f[i].trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
            let code = field(2), prefecture = field(6), city = field(7), town = field(8)
            guard code.utf8.count == 7, code.utf8.allSatisfy({ (48...57).contains($0) }),
                  !prefecture.isEmpty, !city.isEmpty, !town.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            let base = prefecture + city
            let address = field(12) == "1" ? base : base + cleanTown(town)
            if let existing = t[code] {
                // Same code on several rows with different 町域, even without the flag: keep only what they share.
                if existing != address { t[code] = existing.hasPrefix(base) ? base : prefecture }
            } else {
                t[code] = address
            }
        }
        // The nationwide dataset has ~120k distinct codes. Reject partial files and monthly deltas.
        guard t.count >= 100_000 else { throw CocoaError(.fileReadCorruptFile) }
        return t
    }

    /// Strip notes that are not part of a real address.
    nonisolated static func cleanTown(_ s: String) -> String {
        if s == "以下に掲載がない場合" || s.hasSuffix("の次に番地がくる場合") || s.hasSuffix("一円") && s.count <= 6 { return "" }
        // 「大通西（１〜１９丁目）」→「大通西」
        if let i = s.firstIndex(where: { $0 == "（" || $0 == "(" }) { return String(s[..<i]) }
        return s
    }
}

/// 郵便番号 + 住所 fields with automatic fill.
struct ZipAddressFields: View {
    @Binding var postalCode: String
    @Binding var address: String
    /// Lets the recipient list know the postal field is being edited (keeps the row visible while filtered).
    var focus: FocusState<RecipientEditor.Field?>.Binding? = nil
    @ObservedObject private var zip = ZipLookup.shared
    @StateObject private var m = ZipFieldModel()

    var body: some View {
        HStack {
            TextField("郵便番号", text: Binding(get: { postalCode }, set: { new in
                guard new != postalCode else { return }
                postalCode = new
                m.update(code: new, match: zip.lookup(new), address: $address)
            }), prompt: Text("1000001"))
                .modifier(PostalFocus(focus: focus))
            if m.code == postalCode, case .found(let a) = m.match, !address.hasPrefix(a) {
                Button("〒から住所を入れる") { address = a }.buttonStyle(.borderless).font(.callout)
            }
        }
        if !zip.isReady {
            if zip.state == .missing {
                Text("郵便番号データは未取得です。").font(.caption).foregroundStyle(.secondary)
            } else if case .failed = zip.state {
                Text("郵便番号データを取得できませんでした。住所は手で入力してください。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("準備中").font(.caption).foregroundStyle(.secondary)
            }
        } else if m.code == postalCode, m.match == .notFound {
            Text("この郵便番号の住所が見つかりませんでした。住所は手で入力してください。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct PostalFocus: ViewModifier {
    var focus: FocusState<RecipientEditor.Field?>.Binding?
    func body(content: Content) -> some View {
        if let focus { content.focused(focus, equals: .postalCode) } else { content }
    }
}

@MainActor
final class ZipFieldModel: ObservableObject {
    private(set) var code = ""
    @Published private(set) var match = ZipLookup.Match.incomplete

    func update(code: String, match: ZipLookup.Match, address: Binding<String>) {
        self.code = code
        self.match = match
        if case .found(let value) = match, address.wrappedValue.isEmpty { address.wrappedValue = value }
    }
}

struct ZipDataSettingRow: View {
    @ObservedObject private var zip = ZipLookup.shared
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("郵便番号データ（日本郵便）")
                Group {
                    switch zip.state {
                    case .missing: Text("未取得")
                    case .downloading, .loading: Text(zip.isReady ? "更新中（取得済みのデータを使用中）" : "準備中")
                    case .ready(let n): Text("取得済み（\(n)件）：ネットなしで住所を入力できます")
                    case .failed(let msg): Text(msg).foregroundStyle(.red)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if zip.state == .downloading {
                Button("キャンセル") { zip.cancel() }
            } else if zip.state != .loading {
                Button(zip.isReady ? "更新" : "取得する") { zip.start(force: true) }
            }
        }
    }
}
