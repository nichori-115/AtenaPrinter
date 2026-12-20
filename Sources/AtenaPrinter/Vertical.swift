import SwiftUI
import AppKit
import CoreText

enum Vertical {
    enum Token: Equatable {
        case glyph(Character)
        case hyphen
        case tatechuyoko(String)
        case rotatedLatin(String)
        case space(CGFloat)

        var units: CGFloat {
            switch self {
            case .space(let width): return width
            case .rotatedLatin(let word): return max(1.2, CGFloat(word.count) * 0.56 + 0.25)
            case .glyph, .hyphen, .tatechuyoko: return 1
            }
        }

        var isDigit: Bool {
            switch self {
            case .glyph(let c): return c.isASCII && c.isNumber || kanjiDigits.contains(c) || c == "十"
            case .tatechuyoko: return true
            default: return false
            }
        }
    }

    private static let kanjiDigits = Array("〇一二三四五六七八九")

    private static func addressDigit(_ c: Character) -> Int? {
        "0123456789０１２３４５６７８９".contains(c) ? c.wholeNumberValue : nil
    }

    private static func startsWithCounter(_ suffix: ArraySlice<Character>) -> Bool {
        switch suffix.first {
        case "丁": return suffix.dropFirst().first == "目"
        case "番", "階": return true
        case "号": return suffix.dropFirst().first != "室"
        default: return false
        }
    }

    static func tokenizeAddress(_ s: String, digits: AddressDigitStyle = .kanji) -> [Token] {
        let chars = Array(s)
        var tokens: [Token] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            i += 1
            if let first = addressDigit(c) {
                var run = [first]
                while i < chars.count, let d = addressDigit(chars[i]) {
                    run.append(d)
                    i += 1
                }
                if digits == .kanji, run.count == 2, first > 0, startsWithCounter(chars[i...]) {
                    if first > 1 { tokens.append(.glyph(kanjiDigits[first])) }
                    tokens.append(.glyph("十"))
                    if run[1] > 0 { tokens.append(.glyph(kanjiDigits[run[1]])) }
                } else if digits == .tatechuyoko && run.count == 2 {
                    tokens.append(.tatechuyoko("\(first)\(run[1])"))
                } else {
                    for d in run {
                        tokens.append(.glyph(digits == .kanji ? kanjiDigits[d] : Character(String(d))))
                    }
                }
                continue
            }
            if c.isASCII && c.isLetter {
                let start = i - 1
                while i < chars.count && chars[i].isASCII && chars[i].isLetter { i += 1 }
                tokens.append(i - start == 1 ? .glyph(c) : .rotatedLatin(String(chars[start..<i])))
                continue
            }
            switch c {
            case "-", "−", "－", "‐", "―": tokens.append(.hyphen)
            case " ": tokens.append(.space(0.45))
            case "　": tokens.append(.space(0.85))
            default: tokens.append(.glyph(c))
            }
        }
        return tokens
    }

    static func tokenUnits(_ tokens: [Token]) -> CGFloat {
        tokens.reduce(0) { $0 + $1.units }
    }

    static func splitAddress(_ tokens: [Token], maxPerColumn: Int) -> [[Token]] {
        guard tokenUnits(tokens) > CGFloat(maxPerColumn), tokens.count > 1 else { return [tokens] }
        let mid = (tokens.count + 1) / 2
        let lower = max(4, tokens.count - maxPerColumn)
        let upper = min(maxPerColumn, tokens.count - 2)
        var split = mid
        if lower <= upper {
            let candidates = (lower...upper).sorted { abs($0 - mid) < abs($1 - mid) }
            let street = candidates.first { i in
                tokens[i].isDigit && !tokens[i - 1].isDigit && tokens[i - 1] != .hyphen
            }
            let suffix = candidates.first { i in
                guard case .glyph(let c) = tokens[i - 1] else { return false }
                return "都道府県市区郡町村目地".contains(c)
            }
            let space = candidates.first { i in
                if case .space = tokens[i - 1] { return true }
                return false
            }
            split = street ?? suffix ?? space ?? candidates[0]
        }
        let second = tokens[split...].drop { token in
            if case .space = token { return true }
            return false
        }
        return [Array(tokens[..<split]), Array(second)]
    }

    /// Recipient address stays within two columns. A building name is the second column
    /// unless the street address itself cannot fit in one column.
    static func addressColumns(_ address: [Token], building: [Token], maxPerColumn: Int,
                               singleColumnLimit: CGFloat) -> (columns: [[Token]], separateBuilding: Bool) {
        if building.isEmpty {
            return (splitAddress(address, maxPerColumn: maxPerColumn), false)
        }
        if tokenUnits(address) <= singleColumnLimit {
            return ([address], true)
        }
        var columns = splitAddress(address, maxPerColumn: maxPerColumn)
        if columns.count == 1 {
            return ([address], true)
        }
        columns[columns.count - 1].append(.space(0.6))
        columns[columns.count - 1].append(contentsOf: building)
        return (columns, false)
    }

    static func resolveFont(_ name: String, size: CGFloat) -> CTFont {
        let installed = PrintSettings.installedFontNames()
        let mappedName = PrintSettings.preferredFontName(name, installed: installed)
        for candidate in [mappedName, "HiraMinProN-W3", "Hiragino Mincho ProN"] {
            // Looking up a missing Apple font by name can prompt macOS to download it.
            if installed.contains(candidate), let font = NSFont(name: candidate, size: size) {
                return font as CTFont
            }
        }
        return NSFont.systemFont(ofSize: size) as CTFont
    }

    static func drawPostalDigit(_ ctx: GraphicsContext, _ digit: Character, centerX: CGFloat, centerY: CGFloat,
                                size: CGFloat) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular) as CTFont
        ctx.withCGContext { cg in
            drawText(String(digit), font: font, layout: .postalDigit, x: centerX, y: centerY, in: cg)
        }
    }

    static func drawColumn(_ ctx: GraphicsContext, _ text: String, x: CGFloat, top: CGFloat,
                           fontSize: CGFloat, pitch: CGFloat, fontName: String) {
        let tokens: [Token] = text.map { $0 == " " || $0 == "　" ? .space(0.85) : .glyph($0) }
        drawTokens(ctx, tokens, x: x, top: top, fontSize: fontSize, pitch: pitch, fontName: fontName)
    }

    static func drawGlyph(_ ctx: GraphicsContext, _ ch: Character, x: CGFloat, centerY: CGFloat,
                          fontSize: CGFloat, fontName: String) {
        drawTokens(ctx, [.glyph(ch)], x: x, top: centerY - fontSize / 2,
                   fontSize: fontSize, pitch: fontSize, fontName: fontName)
    }

    static func drawTokens(_ ctx: GraphicsContext, _ tokens: [Token], x: CGFloat, top: CGFloat,
                           fontSize: CGFloat, pitch: CGFloat, fontName: String) {
        guard !tokens.isEmpty else { return }
        ctx.withCGContext { cg in
            cg.saveGState()
            defer { cg.restoreGState() }
            cg.setFillColor(NSColor.black.cgColor)
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineWidth(fontSize * 0.065)
            cg.setLineCap(.round)
            let font = resolveFont(fontName, size: fontSize)
            var cursor = top
            for token in tokens {
                let span = pitch * token.units
                let centerY = cursor + span / 2
                cursor += span
                switch token {
                case .space: continue
                case .hyphen:
                    cg.move(to: CGPoint(x: x, y: centerY - fontSize * 0.28))
                    cg.addLine(to: CGPoint(x: x, y: centerY + fontSize * 0.28))
                    cg.strokePath()
                case .glyph(let c):
                    drawText(String(c), font: font, layout: c.isASCII ? .horizontal : .vertical, x: x, y: centerY, in: cg)
                case .tatechuyoko(let pair):
                    let small = resolveFont(fontName, size: fontSize * 0.68)
                    drawText(pair, font: small, layout: .horizontal, x: x, y: centerY, maxWidth: fontSize * 0.90, in: cg)
                case .rotatedLatin(let word):
                    let latinFont = resolveFont(fontName, size: fontSize * 0.86)
                    drawText(word, font: latinFont, layout: .clockwise, x: x, y: centerY, maxWidth: span * 0.92, in: cg)
                }
            }
        }
    }

    private enum Layout { case vertical, horizontal, clockwise, postalDigit }

    private static func drawText(_ text: String, font: CTFont, layout: Layout, x: CGFloat, y: CGFloat,
                                 maxWidth: CGFloat = .infinity, in cg: CGContext) {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black.cgColor
        ]
        if layout == .vertical { attributes[NSAttributedString.Key(kCTVerticalFormsAttributeName as String)] = true }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.textMatrix = .identity
        cg.textPosition = .zero
        cg.translateBy(x: x, y: y)
        if layout == .clockwise {
            // Core Text's reading axis points down the column and ascenders point right.
            cg.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
        } else {
            cg.scaleBy(x: 1, y: -1)
        }
        if layout != .vertical {
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            guard !bounds.isEmpty else { return }
            if bounds.width > maxWidth { cg.scaleBy(x: maxWidth / bounds.width, y: 1) }
            // Postal digits share a baseline even when individual outlines overshoot the cap.
            let midY = layout == .postalDigit ? CTFontGetCapHeight(font) / 2 : bounds.midY
            cg.translateBy(x: -bounds.midX, y: -midY)
            CTLineDraw(line, cg)
            return
        }

        // Preserve the font's placement within the vertical cell, including small kana and punctuation.
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName].map { $0 as! CTFont } ?? font
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            for var glyph in glyphs {
                var offset = CGSize.zero, advance = CGSize.zero
                CTFontGetVerticalTranslationsForGlyphs(runFont, &glyph, &offset, 1)
                CTFontGetAdvancesForGlyphs(runFont, .vertical, &glyph, &advance, 1)
                // Core Text translates from the top-center pen to the glyph origin in y-up space.
                var origin = CGPoint(x: offset.width, y: advance.width / 2 + offset.height)
                CTFontDrawGlyphs(runFont, &glyph, &origin, 1, cg)
            }
        }
    }
}
