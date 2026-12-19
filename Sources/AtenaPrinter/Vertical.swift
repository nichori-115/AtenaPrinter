import SwiftUI
import AppKit
import CoreText

enum Vertical {
    enum Token: Equatable {
        case glyph(Character)
        case hyphen
        case tatechuyoko(String)
        case space(CGFloat)

        var units: CGFloat {
            if case .space(let width) = self { return width }
            return 1
        }

        var isDigit: Bool {
            switch self {
            case .glyph(let c): return c.isASCII && c.isNumber || kanjiDigits.contains(c)
            case .tatechuyoko: return true
            default: return false
            }
        }
    }

    private static let kanjiDigits = Array("〇一二三四五六七八九")

    static func tokenizeAddress(_ s: String, digits: AddressDigitStyle = .kanji) -> [Token] {
        var tokens: [Token] = []
        var run: [Int] = []
        func flushDigits() {
            if digits == .tatechuyoko && run.count == 2 {
                tokens.append(.tatechuyoko("\(run[0])\(run[1])"))
            } else {
                for d in run {
                    tokens.append(.glyph(digits == .kanji ? kanjiDigits[d] : Character(String(d))))
                }
            }
            run.removeAll(keepingCapacity: true)
        }
        for c in s {
            if "0123456789０１２３４５６７８９".contains(c), let d = c.wholeNumberValue {
                run.append(d)
                continue
            }
            flushDigits()
            switch c {
            case "-", "−", "－", "‐", "―": tokens.append(.hyphen)
            case " ": tokens.append(.space(0.45))
            case "　": tokens.append(.space(0.85))
            default: tokens.append(.glyph(c))
            }
        }
        flushDigits()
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
            let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
            var cursor = top
            for token in tokens {
                let centerY = cursor + pitch / 2
                cursor += pitch * token.units
                switch token {
                case .space: continue
                case .hyphen:
                    cg.move(to: CGPoint(x: x, y: centerY - fontSize * 0.28))
                    cg.addLine(to: CGPoint(x: x, y: centerY + fontSize * 0.28))
                    cg.strokePath()
                case .glyph(let c):
                    drawText(String(c), font: font, vertical: !c.isASCII, x: x, y: centerY, in: cg)
                case .tatechuyoko(let pair):
                    let small = CTFontCreateWithName(fontName as CFString, fontSize * 0.68, nil)
                    drawText(pair, font: small, vertical: false, x: x, y: centerY, maxWidth: fontSize * 0.90, in: cg)
                }
            }
        }
    }

    private static func drawText(_ text: String, font: CTFont, vertical: Bool, x: CGFloat, y: CGFloat,
                                 maxWidth: CGFloat = .infinity, in cg: CGContext) {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black.cgColor
        ]
        if vertical { attributes[NSAttributedString.Key(kCTVerticalFormsAttributeName as String)] = true }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.textMatrix = .identity
        cg.textPosition = .zero
        cg.translateBy(x: x, y: y)
        cg.scaleBy(x: 1, y: -1)
        if !vertical {
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            guard !bounds.isEmpty else { return }
            if bounds.width > maxWidth { cg.scaleBy(x: maxWidth / bounds.width, y: 1) }
            cg.translateBy(x: -bounds.midX, y: -bounds.midY)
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
