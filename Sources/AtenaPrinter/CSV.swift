import Foundation

struct CSVColumnMap: Equatable {
    var postalCode: Int?
    var address1: Int?
    var address2: Int?
    var lastName: Int?
    var firstName: Int?
    var fullName: Int?
    var honorific: Int?
    var sending: Int?
    var mourning: Int?
    var sender: Int?
    var renmei: [Int] = []
}

enum CSVImportKind {
    case appHeaders
    case columns(CSVColumnMap)
}

/// CSV import. Header row required. Recognised columns:
/// 郵便番号, 住所1, 住所2, 姓, 名, 連名1…連名9 (or 連名 with "・" / "/" separated names), 敬称, 送る, 喪中, 差出人
enum CSVImporter {
    enum CSVError: LocalizedError {
        case ambiguousSender
        case invalidFlag(String, String)

        var errorDescription: String? {
            switch self {
            case .ambiguousSender:
                "差出人を区別できません。使用中のパターンに重複しない名前を付けてから書き出してください。"
            case let .invalidFlag(column, value):
                "「\(column)」列の「\(value)」を読み取れません。1（はい）か 0（いいえ）を指定してください。"
            }
        }
    }

    private static func patterns(_ senders: [Sender]) -> [String: [Sender]] {
        Dictionary(grouping: senders) { $0.label.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", inQuotes = false
        var it = Array(text.replacingOccurrences(of: "\r\n", with: "\n")).makeIterator()
        var pending: Character? = nil
        while let c = pending ?? it.next() {
            pending = nil
            if inQuotes {
                if c == "\"" {
                    if let n = it.next() { if n == "\"" { field.append("\"") } else { inQuotes = false; pending = n } }
                    else { inQuotes = false }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r": row.append(field); field = ""; rows.append(row); row = []
                default: field.append(c)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    /// Export in the same format the importer reads. UTF-8 with BOM so Excel opens it correctly.
    static func export(_ list: [Recipient], senders: [Sender]) throws -> String {
        let byName = patterns(senders)
        let maxRenmei = max(2, list.map(\.renmei.count).max() ?? 0)
        func q(_ s: String) -> String {
            s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var header = ["郵便番号", "住所1", "住所2", "姓", "名"]
        header += (1...maxRenmei).map { "連名\($0)" }
        header += ["敬称", "送る", "喪中", "差出人"]
        var lines = [header.joined(separator: ",")]
        for r in list {
            var row = [r.postalCode, r.address1, r.address2, r.lastName, r.firstName]
            row += (0..<maxRenmei).map { $0 < r.renmei.count ? r.renmei[$0].text : "" }
            var label = ""
            if let id = r.senderID {
                guard let pattern = senders.first(where: { $0.id == id }) else { throw CSVError.ambiguousSender }
                label = pattern.label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !label.isEmpty, byName[label]?.count == 1 else { throw CSVError.ambiguousSender }
            }
            // Preserve the underlying preference, even when mourning temporarily masks it.
            row += [r.honorific, r.selected ? "1" : "0", r.isMourning ? "1" : "0", label]
            lines.append(row.map(q).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func table(from text: String) -> (headers: [String], rows: [[String]]) {
        let rows = parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let header = rows.first else { return ([], []) }
        return (header.map { $0.trimmingCharacters(in: .whitespaces) }, Array(rows.dropFirst()))
    }

    static func guessMap(headers: [String]) -> CSVColumnMap {
        let h = headers.map { $0.trimmingCharacters(in: .whitespaces) }
        func idx(_ names: String...) -> Int? { h.firstIndex { names.contains($0) } }
        var map = CSVColumnMap()
        map.postalCode = idx("郵便番号", "zip", "postal")
        map.address1 = idx("住所1", "住所", "address1")
        map.address2 = idx("住所2", "address2")
        map.lastName = idx("姓", "last")
        map.firstName = idx("名", "first")
        map.fullName = idx("氏名", "名前", "name")
        map.honorific = idx("敬称", "honorific")
        map.sending = idx("送る")
        map.mourning = idx("喪中")
        map.sender = idx("差出人")
        map.renmei = h.indices.filter { h[$0].hasPrefix("連名") }
        return map
    }

    static func recipients(from text: String, senders: [Sender]) throws
        -> (recipients: [Recipient], unresolved: Set<String>) {
        try recipients(from: text, senders: senders, kind: .appHeaders)
    }

    static func recipients(from text: String, senders: [Sender], kind: CSVImportKind) throws
        -> (recipients: [Recipient], unresolved: Set<String>) {
        let (headers, rows) = table(from: text)
        guard !headers.isEmpty else { return ([], []) }
        let map: CSVColumnMap
        let splitFullName: Bool
        switch kind {
        case .appHeaders:
            var guessed = guessMap(headers: headers)
            guessed.fullName = nil
            map = guessed
            splitFullName = false
        case .columns(let columns):
            map = columns
            splitFullName = true
        }

        let byName = patterns(senders)
        var unresolved = Set<String>()
        let recipients = try rows.map { r in
            func v(_ i: Int?) -> String { guard let i, i < r.count else { return "" }; return r[i].trimmingCharacters(in: .whitespaces) }
            func flag(_ column: Int?, fallback: Bool) throws -> Bool {
                guard let column else { return fallback }
                switch v(column).lowercased() {
                case "": return fallback
                case "1", "true", "yes", "はい": return true
                case "0", "false", "no", "いいえ": return false
                default:
                    let name = column < headers.count ? headers[column] : ""
                    throw CSVError.invalidFlag(name, v(column))
                }
            }
            var rec = Recipient()
            rec.postalCode = v(map.postalCode); rec.address1 = v(map.address1); rec.address2 = v(map.address2)
            rec.lastName = v(map.lastName); rec.firstName = v(map.firstName)
            if splitFullName, rec.lastName.isEmpty, rec.firstName.isEmpty {
                let full = v(map.fullName)
                if !full.isEmpty {
                    let parts = full.split(whereSeparator: { $0 == " " || $0 == "　" }).map(String.init)
                    rec.lastName = parts.first ?? ""
                    rec.firstName = parts.dropFirst().joined(separator: " ")
                }
            }
            if let honorific = map.honorific, !v(honorific).isEmpty { rec.honorific = v(honorific) }
            rec.selected = try flag(map.sending, fallback: true)
            rec.isMourning = try flag(map.mourning, fallback: false)
            let label = v(map.sender)
            if !label.isEmpty {
                if let matches = byName[label], matches.count == 1 {
                    rec.senderID = matches[0].id
                } else {
                    unresolved.insert(label)
                }
            }
            rec.renmei = map.renmei.flatMap {
                v($0).split(whereSeparator: { "・/／,、".contains($0) }).map { GivenName(String($0)) }
            }
            return rec
        }
        return (recipients, unresolved)
    }
}
