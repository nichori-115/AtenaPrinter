import Foundation

/// CSV import. Header row required. Recognised columns:
/// 郵便番号, 住所1, 住所2, 姓, 名, 連名1…連名9 (or 連名 with "・" / "/" separated names), 敬称
enum CSVImporter {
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
    static func export(_ list: [Recipient]) -> String {
        let maxRenmei = max(2, list.map(\.renmei.count).max() ?? 0)
        func q(_ s: String) -> String {
            s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var header = ["郵便番号", "住所1", "住所2", "姓", "名"]
        header += (1...maxRenmei).map { "連名\($0)" }
        header.append("敬称")
        var lines = [header.joined(separator: ",")]
        for r in list {
            var row = [r.postalCode, r.address1, r.address2, r.lastName, r.firstName]
            row += (0..<maxRenmei).map { $0 < r.renmei.count ? r.renmei[$0] : "" }
            row.append(r.honorific)
            lines.append(row.map(q).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func recipients(from text: String) -> [Recipient] {
        let rows = parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let header = rows.first else { return [] }
        let h = header.map { $0.trimmingCharacters(in: .whitespaces) }
        func idx(_ names: String...) -> Int? { h.firstIndex { names.contains($0) } }
        let iZip = idx("郵便番号", "zip", "postal"), iA1 = idx("住所1", "住所", "address1")
        let iA2 = idx("住所2", "address2"), iL = idx("姓", "last"), iF = idx("名", "first")
        let iH = idx("敬称", "honorific")
        let renmeiCols = h.indices.filter { h[$0].hasPrefix("連名") }

        return rows.dropFirst().map { r in
            func v(_ i: Int?) -> String { guard let i, i < r.count else { return "" }; return r[i].trimmingCharacters(in: .whitespaces) }
            var rec = Recipient()
            rec.postalCode = v(iZip); rec.address1 = v(iA1); rec.address2 = v(iA2)
            rec.lastName = v(iL); rec.firstName = v(iF)
            if let iH, !v(iH).isEmpty { rec.honorific = v(iH) }
            rec.renmei = renmeiCols.flatMap { v($0).split(whereSeparator: { "・/／,、".contains($0) }).map(String.init) }
            return rec
        }
    }
}
