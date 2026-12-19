import SwiftUI

/// Helpers for 縦書き (vertical Japanese) text drawn glyph-by-glyph in a Canvas.
enum Vertical {
    static let kanjiDigits: [Character: String] = [
        "0": "〇", "1": "一", "2": "二", "3": "三", "4": "四",
        "5": "五", "6": "六", "7": "七", "8": "八", "9": "九",
        "０": "〇", "１": "一", "２": "二", "３": "三", "４": "四",
        "５": "五", "６": "六", "７": "七", "８": "八", "９": "九",
    ]
    static let verticalForms: [Character: Character] = [
        "(": "︵", ")": "︶", "（": "︵", "）": "︶", "「": "﹁", "」": "﹂",
        "『": "﹃", "』": "﹄", "【": "︻", "】": "︼",
    ]
    /// Glyphs that must be rotated 90° to read correctly in a vertical column.
    static let rotated: Set<Character> = ["ー", "-", "−", "－", "‐", "―", "〜", "～", "~", "…", "‥", "=", "＝"]
    static let punctuation: Set<Character> = ["、", "。", "，", "．", ",", "."]
    static let small: Set<Character> = Set("ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ")

    /// Convert an address for vertical printing: digits → kanji, hyphens → ー.
    static func prepareAddress(_ s: String) -> String {
        var out = ""
        for c in s {
            if let k = kanjiDigits[c] { out += k }
            else if "-−－‐―".contains(c) { out += "ー" }
            else if c == " " || c == "　" { out += "　" }
            else { out.append(c) }
        }
        return out
    }

    /// Draw a vertical column. `pitch` is distance between glyph centres.
    static func drawColumn(_ ctx: GraphicsContext, _ text: String, x: CGFloat, top: CGFloat,
                           fontSize: CGFloat, pitch: CGFloat, fontName: String) {
        var y = top + pitch / 2
        for raw in text {
            let c = verticalForms[raw] ?? raw
            if c == "　" { y += pitch; continue }
            let t = ctx.resolve(Text(String(c)).font(.custom(fontName, size: fontSize)).foregroundColor(.black))
            if rotated.contains(c) {
                var r = ctx
                r.translateBy(x: x, y: y)
                r.rotate(by: .degrees(90))
                r.draw(t, at: .zero, anchor: .center)
            } else if punctuation.contains(c) {
                ctx.draw(t, at: CGPoint(x: x + fontSize * 0.6, y: y - fontSize * 0.6), anchor: .center)
            } else if small.contains(c) {
                ctx.draw(t, at: CGPoint(x: x + fontSize * 0.12, y: y - fontSize * 0.12), anchor: .center)
            } else {
                ctx.draw(t, at: CGPoint(x: x, y: y), anchor: .center)
            }
            y += pitch
        }
    }
}
