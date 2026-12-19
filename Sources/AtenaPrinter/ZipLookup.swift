import Foundation
import SwiftUI
import CoreLocation

/// 郵便番号 → 住所 lookup, offline.
///
/// Uses Japan Post's public data (utf_ken_all.zip, UTF-8, one line per record).
/// The user downloads it once from inside the app; it is cached in Application Support.
@MainActor
final class ZipLookup: ObservableObject {
    static let shared = ZipLookup()
    static let sourceURL = URL(string: "https://www.post.japanpost.jp/zipcode/utf/zip/utf_ken_all.zip")!

    enum State: Equatable { case missing, downloading, loading, ready(Int), failed(String) }
    @Published private(set) var state: State = .missing
    private var table: [String: String] = [:]

    private var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AtenaPrinter", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var csvURL: URL { dir.appendingPathComponent("utf_ken_all.csv") }

    var isReady: Bool { if case .ready = state { return true } else { return false } }

    private init() {
        // Japan Post data (~2MB, free, no copyright claimed) is the primary source.
        // Fetch it automatically on first launch; until it arrives, CLGeocoder fills in (市区町村まで).
        if FileManager.default.fileExists(atPath: csvURL.path) { load() } else { download() }
    }

    /// Address for a 7-digit code (any non-digits ignored), or nil.
    func lookup(_ code: String) -> String? {
        let digits = code.filter(\.isNumber)
        guard digits.count == 7 else { return nil }
        return table[String(digits)]
    }

    /// Offline data first; otherwise ask macOS (CLGeocoder, needs network). nil if not found.
    func resolve(_ code: String) async -> String? {
        if let a = lookup(code) { return a }
        let d = code.filter(\.isNumber)
        guard d.count == 7 else { return nil }
        if let hit = geoCache[d] { return hit }
        let zip = "\(d.prefix(3))-\(d.suffix(4))"
        let marks = try? await CLGeocoder().geocodeAddressString("〒\(zip) 日本", in: nil,
                                                                  preferredLocale: Locale(identifier: "ja_JP"))
        // Only trust a result whose postal code matches what was typed.
        guard let p = marks?.first(where: { ($0.postalCode ?? "").filter(\.isNumber) == d }) else { return nil }
        let parts = [p.administrativeArea, p.locality, p.subLocality].compactMap { $0 }
        var out = ""
        for part in parts where !out.hasSuffix(part) { out += part }
        guard !out.isEmpty else { return nil }
        geoCache[d] = out
        return out
    }
    private var geoCache: [String: String] = [:]

    func download() {
        state = .downloading
        let dest = csvURL, dir = self.dir
        Task.detached {
            do {
                let (tmp, resp) = try await URLSession.shared.download(from: Self.sourceURL)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let zip = dir.appendingPathComponent("utf_ken_all.zip")
                try? FileManager.default.removeItem(at: zip)
                try FileManager.default.moveItem(at: tmp, to: zip)
                // macOS ships /usr/bin/unzip; extract the single CSV to stdout.
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                p.arguments = ["-p", zip.path]
                let pipe = Pipe(); p.standardOutput = pipe
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                guard p.terminationStatus == 0, !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                try data.write(to: dest, options: .atomic)
                try? FileManager.default.removeItem(at: zip)
                await MainActor.run { self.load() }
            } catch {
                await MainActor.run { self.state = .failed("ダウンロードに失敗しました: \(error.localizedDescription)") }
            }
        }
    }

    private func load() {
        state = .loading
        let url = csvURL
        Task.detached {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let t = Self.parse(text)
            await MainActor.run {
                self.table = t
                self.state = t.isEmpty ? .failed("郵便番号データを読み込めませんでした") : .ready(t.count)
            }
        }
    }

    /// Parse KEN_ALL (UTF-8 edition). Columns: 0 団体コード, 2 郵便番号, 6 都道府県, 7 市区町村, 8 町域.
    nonisolated static func parse(_ text: String) -> [String: String] {
        var t: [String: String] = [:]
        t.reserveCapacity(130_000)
        for line in text.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
            guard f.count > 8, f[2].count == 7 else { continue }
            if t[f[2]] != nil { continue }   // several towns share a code: keep the first, it's what most people mean
            t[f[2]] = f[6] + f[7] + cleanTown(f[8])
        }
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
            TextField("郵便番号", text: $postalCode, prompt: Text("1000001"))
                .modifier(PostalFocus(focus: focus))
                .onChange(of: postalCode) { _, new in m.update(code: new, address: address) { address = $0 } }
                .onAppear { m.update(code: postalCode, address: address, apply: nil) }
            if m.searching { ProgressView().controlSize(.small) }
            if let a = m.found, !address.hasPrefix(a) {
                Button("〒から住所を入れる") { address = a }.buttonStyle(.borderless).font(.callout)
            }
        }
        if m.notFound {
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
    @Published var found: String?
    @Published var searching = false
    @Published var notFound = false
    private var task: Task<Void, Never>?

    /// `apply` is called to fill the address only when it was empty.
    func update(code: String, address: String, apply: ((String) -> Void)?) {
        task?.cancel(); found = nil; notFound = false
        guard code.filter(\.isNumber).count == 7 else { searching = false; return }
        searching = true
        task = Task {
            let a = await ZipLookup.shared.resolve(code)
            guard !Task.isCancelled else { return }
            searching = false
            found = a; notFound = (a == nil)
            if let a, address.isEmpty { apply?(a) }
        }
    }
}

/// Optional offline data (used before the network lookup when present).
struct ZipDataSettingRow: View {
    @ObservedObject private var zip = ZipLookup.shared
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("郵便番号データ（日本郵便）")
                Group {
                    switch zip.state {
                    case .missing: Text("未取得：取得するまでは市区町村までの入力になります")
                    case .downloading, .loading: Text("準備中…")
                    case .ready(let n): Text("取得済み（\(n)件）：ネットなしで住所を入力できます")
                    case .failed(let msg): Text(msg).foregroundStyle(.red)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if case .downloading = zip.state {} else if case .loading = zip.state {} else {
                Button(zip.isReady ? "更新" : "取得する") { zip.download() }
            }
        }
    }
}
