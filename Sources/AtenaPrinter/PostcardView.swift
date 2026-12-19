import SwiftUI

/// Japanese postcard: 100mm × 148mm.
enum Postcard {
    static let widthMM: CGFloat = 100
    static let heightMM: CGFloat = 148
    static let mmToPt: CGFloat = 72 / 25.4
    static var sizePt: CGSize { CGSize(width: widthMM * mmToPt, height: heightMM * mmToPt) }

    // Japan Post 郵便番号・バーコードマニュアル, Fig. 2: inner edges, 8 mm right margin.
    static let zipBoxesX: [CGFloat] = [44.3, 51.3, 58.3, 65.9, 72.7, 79.5, 86.3]
    static let zipTop: CGFloat = 12, zipW: CGFloat = 5.7, zipH: CGFloat = 8
    // Estimated from the 2027 無地（インクジェット紙）illustration, not a JIS specification.
    static let senderZipX: [CGFloat] = [5.5, 9.5, 13.5, 18.5, 22.5, 26.5, 30.5]
    static let senderZipTop: CGFloat = 122.5, senderZipW: CGFloat = 4, senderZipH: CGFloat = 6.5
    static let senderBottom = senderZipTop - 2.5

    // With a 16 mm name block, leave 10 mm on the left and room before the recipient at 40 mm.
    static func senderShift(for nameCount: Int) -> CGFloat { nameCount >= 3 ? 3 : 0 }
}

struct PostcardView: View {
    var recipient: Recipient
    var sender: Sender
    var settings: PrintSettings
    /// Preview draws a card background + guide boxes; print output draws ink only.
    var forPrint = false

    var body: some View {
        Canvas { ctx, size in
            let s = size.width / Postcard.widthMM   // points per mm in this canvas
            if !forPrint {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                if settings.showGuides { drawGuides(ctx, s) }
            }
            var c = ctx
            c.translateBy(x: settings.offsetX * s, y: settings.offsetY * s)
            drawRecipient(c, s)
            if sender.enabled { drawSender(c, s) }
        }
        .aspectRatio(Postcard.widthMM / Postcard.heightMM, contentMode: .fit)
    }

    // MARK: guides
    private func drawGuides(_ ctx: GraphicsContext, _ s: CGFloat) {
        let red = Color.red.opacity(0.6)
        for (i, x) in Postcard.zipBoxesX.enumerated() {
            let stroke = (i < 3 ? 0.5 : 0.3) * s
            let inner = CGRect(x: x * s, y: Postcard.zipTop * s, width: Postcard.zipW * s, height: Postcard.zipH * s)
            ctx.stroke(Path(inner.insetBy(dx: -stroke / 2, dy: -stroke / 2)), with: .color(red), lineWidth: stroke)
        }
        var hyphen = Path()
        let middle = (Postcard.zipTop + Postcard.zipH / 2) * s
        hyphen.move(to: CGPoint(x: (Postcard.zipBoxesX[2] + Postcard.zipW) * s, y: middle))
        hyphen.addLine(to: CGPoint(x: Postcard.zipBoxesX[3] * s, y: middle))
        ctx.stroke(hyphen, with: .color(red), lineWidth: 0.5 * s)
        for x in Postcard.senderZipX {
            ctx.stroke(Path(CGRect(x: x * s, y: Postcard.senderZipTop * s, width: Postcard.senderZipW * s, height: Postcard.senderZipH * s)),
                       with: .color(red), style: StrokeStyle(lineWidth: 0.2 * s, dash: [0.8 * s, 0.4 * s]))
        }
        // stamp area
        ctx.stroke(Path(CGRect(x: 8 * s, y: 8 * s, width: 22 * s, height: 26 * s)), with: .color(red.opacity(0.5)), lineWidth: 0.6)
    }

    // MARK: postal code
    private func drawZip(_ ctx: GraphicsContext, _ zip: String, boxes: [CGFloat], top: CGFloat,
                         w: CGFloat, h: CGFloat, fontMM: CGFloat, _ s: CGFloat) {
        let digits = zip.compactMap { c -> Character? in
            if let v = c.wholeNumberValue { return Character(String(v)) } else { return nil }
        }
        for (i, d) in digits.prefix(boxes.count).enumerated() {
            let t = ctx.resolve(Text(String(d)).font(.system(size: fontMM * s, weight: .regular, design: .default).monospacedDigit()))
            ctx.draw(t, at: CGPoint(x: (boxes[i] + w / 2) * s, y: (top + h / 2) * s), anchor: .center)
        }
    }

    // MARK: recipient
    private func drawRecipient(_ ctx: GraphicsContext, _ s: CGFloat) {
        let font = settings.fontName
        drawZip(ctx, recipient.postalCode, boxes: Postcard.zipBoxesX, top: Postcard.zipTop,
                w: Postcard.zipW, h: Postcard.zipH, fontMM: 6.0, s)

        // Address: right-most column(s).
        let a1 = Vertical.prepareAddress(recipient.address1)
        let a2 = Vertical.prepareAddress(recipient.address2)
        let addrTop: CGFloat = 26, addrBottom: CGFloat = 128
        var addrFont: CGFloat = 5.2
        let avail = addrBottom - addrTop
        if CGFloat(a1.count) * addrFont > avail { addrFont = max(3.0, avail / CGFloat(a1.count)) }
        Vertical.drawColumn(ctx, a1, x: 90 * s, top: addrTop * s, fontSize: addrFont * s,
                            pitch: addrFont * s, fontName: font)
        if !a2.isEmpty {
            var f2 = min(addrFont, 4.6)
            let top2 = addrTop + addrFont * 3
            if CGFloat(a2.count) * f2 > addrBottom - top2 { f2 = max(2.8, (addrBottom - top2) / CGFloat(a2.count)) }
            Vertical.drawColumn(ctx, a2, x: 83 * s, top: top2 * s, fontSize: f2 * s, pitch: f2 * s, fontName: font)
        }

        var given = recipient.givenNames
        if settings.familyAbbreviation && given.count >= 4 { given = [given[0], "ご家族"] }
        drawNames(ctx, s, lastName: recipient.lastName, given: given,
                  honorific: recipient.honorific, centerX: 50, top: 30, bottom: 118,
                  maxFont: 11, maxWidth: 34, leftLimit: 40, font: font)
    }

    /// 連名 layout:
    /// - columns right → left, main person first
    /// - surname printed once, in the first column only
    /// - every given name starts at the same height
    /// - every honorific (様) sits on the same baseline
    private func drawNames(_ ctx: GraphicsContext, _ s: CGFloat, lastName: String, given: [String],
                           honorific: String, centerX: CGFloat, top: CGFloat, bottom: CGFloat,
                           maxFont: CGFloat, maxWidth: CGFloat, leftLimit: CGFloat = 0,
                           colRatio: CGFloat = 1.35, centerVertically: Bool = false, font: String) {
        let names = given.isEmpty ? [""] : given
        let n = CGFloat(names.count)
        let lastLen = CGFloat(lastName.count)
        let maxGiven = CGFloat(names.map(\.count).max() ?? 0)
        let hon = honorific
        let honLen = CGFloat(hon.count)

        // Height in units of "font size": surname + gap + longest given + gap + honorific.
        let gapLastGiven: CGFloat = lastLen > 0 ? 1.0 : 0
        let gapGivenHon: CGFloat = honLen > 0 ? 0.5 : 0
        let units = lastLen + gapLastGiven + maxGiven + gapGivenHon + honLen
        var f = maxFont
        if units > 0 { f = min(f, (bottom - top) / units) }
        if n > 1 { f = min(f, maxWidth / (1 + (n - 1) * colRatio)) }

        let colGap = f * colRatio
        var firstX = centerX + (n - 1) * colGap / 2
        let leftmost = firstX - (n - 1) * colGap - f / 2
        if leftmost < leftLimit { firstX += leftLimit - leftmost }
        // 3人以上は列幅で字が小さくなり、名前が上に固まる。手書きの見本のように字間を広げ、
        // 余った高さは上下に配分して、宛名を面の中ほどに置く。
        var p = f, top = top
        if centerVertically {
            // 差出人: 字間は詰めたまま、余った高さの真ん中に置く
            top += max(0, (bottom - top) - units * p) / 2
        } else if n >= 3 && units > 0 {
            p = min(f * (n >= 4 ? 2.0 : 1.6), (bottom - top) / units)
            top += max(0, (bottom - top) - units * p) * 0.35
        }
        let givenTop = top + (lastLen + gapLastGiven) * p
        let honTop = givenTop + (maxGiven + gapGivenHon) * p

        if lastLen > 0 {
            Vertical.drawColumn(ctx, lastName, x: firstX * s, top: top * s, fontSize: f * s, pitch: p * s, fontName: font)
        }
        for (i, g) in names.enumerated() {
            let x = (firstX - CGFloat(i) * colGap) * s
            let len = CGFloat(g.count)
            // Short names: 均等割付 spreads them to the longest name's height; 頭揃え leaves them top-aligned.
            if len > 0 {
                if len < maxGiven && len > 1 && settings.nameAlign == .justify {
                    let pitch = (maxGiven - 1) * p / (len - 1)
                    var y = givenTop
                    for ch in g {
                        Vertical.drawColumn(ctx, String(ch), x: x, top: y * s, fontSize: f * s, pitch: f * s, fontName: font)
                        y += pitch
                    }
                } else if len == 1 && maxGiven > 1 && settings.singleCharPosition == .center {
                    Vertical.drawColumn(ctx, g, x: x, top: (givenTop + (maxGiven - 1) * p / 2) * s,
                                        fontSize: f * s, pitch: p * s, fontName: font)
                } else {
                    Vertical.drawColumn(ctx, g, x: x, top: givenTop * s, fontSize: f * s, pitch: p * s, fontName: font)
                }
            }
            if honLen > 0 {
                Vertical.drawColumn(ctx, hon, x: x, top: honTop * s, fontSize: f * s, pitch: f * s, fontName: font)
            }
        }
    }

    // MARK: sender
    private func drawSender(_ ctx: GraphicsContext, _ s: CGFloat) {
        let font = settings.fontName
        drawZip(ctx, sender.postalCode, boxes: Postcard.senderZipX, top: Postcard.senderZipTop,
                w: Postcard.senderZipW, h: Postcard.senderZipH, fontMM: 4.2, s)
        func drawAddress(shift: CGFloat) {
            let a1 = Vertical.prepareAddress(sender.address1)
            let a2 = Vertical.prepareAddress(sender.address2)
            let top: CGFloat = 68, bottom = Postcard.senderBottom
            let af = min(3.4, (bottom - top) / CGFloat(max(1, a1.count)))
            Vertical.drawColumn(ctx, a1, x: (32 + shift) * s, top: top * s, fontSize: af * s, pitch: af * s, fontName: font)
            if !a2.isEmpty {
                let top2 = top + af * 2
                let size = min(af, (bottom - top2) / CGFloat(a2.count))
                Vertical.drawColumn(ctx, a2, x: (27.5 + shift) * s, top: top2 * s, fontSize: size * s, pitch: size * s, fontName: font)
            }
        }
        var given = sender.givenNames.map(\.text).filter { !$0.isEmpty }
        if settings.senderFamilyAbbreviation && given.count >= 4 { given = [given[0], "家族一同"] }
        if !sender.lastName.isEmpty || !given.isEmpty {
            let center: CGFloat = given.count > 1 ? 15 : 17
            drawNames(ctx, s, lastName: sender.lastName, given: given, honorific: "",
                      centerX: given.count >= 3 ? 17.5 : center, top: 80, bottom: Postcard.senderBottom,
                      maxFont: 5.5, maxWidth: given.count >= 3 ? 15 : 16,
                      colRatio: given.count >= 3 ? 1.15 : 1.35, centerVertically: given.count >= 3, font: font)
        }
        drawAddress(shift: Postcard.senderShift(for: given.count))
    }
}
