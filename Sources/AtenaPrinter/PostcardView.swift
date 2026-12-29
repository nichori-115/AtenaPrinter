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

    // Printed parts of the 2027 年賀はがき address side, read from Japan Post's 別紙2 illustration
    // (無地・インクジェット紙, about 8.7 px per mm). Estimates, not guaranteed product dimensions.
    // The bottom band holds the sender postal boxes, the FSC mark and notice text, and the lottery number.
    static let printedBandTop: CGFloat = 122.5
    static let printedAreas: [CGRect] = [
        CGRect(x: 7, y: 7.5, width: 23.5, height: 26),      // 料額印面 and the NIPPON line
        CGRect(x: 11.5, y: 33.5, width: 14.5, height: 23),  // 消印の図柄
        CGRect(x: 0, y: printedBandTop, width: widthMM, height: heightMM - printedBandTop)
    ]
    /// Ink kept this far from the printed areas.
    static let printedAreaClearance: CGFloat = 1
    static let recipientAddressTop: CGFloat = 26
    static var recipientAddressBottom: CGFloat { printedBandTop - printedAreaClearance }
    static let recipientAddressX: CGFloat = 89.2

    /// The recipient address, fitted between the postal-code boxes and the printed band at the bottom.
    static func recipientAddressPlacement(_ recipient: Recipient, settings: PrintSettings) -> Vertical.AddressPlacement {
        Vertical.recipientAddress(Vertical.tokenizeAddress(recipient.address1, digits: settings.addressDigits),
                                  building: Vertical.tokenizeAddress(recipient.address2, digits: settings.addressDigits),
                                  x: Postcard.recipientAddressX, top: Postcard.recipientAddressTop,
                                  bottom: Postcard.recipientAddressBottom)
    }

    /// A short note when the address only fits below the usual minimum size.
    static func addressWarning(_ recipient: Recipient, settings: PrintSettings) -> String? {
        recipientAddressPlacement(recipient, settings: settings).isCramped ? "住所が長く文字が小さめ" : nil
    }

    // Three or more names use the postal-code span, so the address stays nearer that span.
    static func senderShift(for nameCount: Int) -> CGFloat { nameCount >= 3 ? 1.5 : 0 }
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
        // Printed stamp, postmark and lottery band of a 年賀はがき: shown only on screen, never printed.
        for area in Postcard.printedAreas {
            let rect = CGRect(x: area.minX * s, y: area.minY * s, width: area.width * s, height: area.height * s)
            ctx.fill(Path(rect), with: .color(red.opacity(0.06)))
            ctx.stroke(Path(rect), with: .color(red.opacity(0.4)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
        }
    }

    // MARK: postal code
    private func drawZip(_ ctx: GraphicsContext, _ zip: String, boxes: [CGFloat], top: CGFloat,
                         w: CGFloat, h: CGFloat, fontMM: CGFloat, _ s: CGFloat) {
        let digits = zip.compactMap { c -> Character? in
            if let v = c.wholeNumberValue { return Character(String(v)) } else { return nil }
        }
        for (i, d) in digits.prefix(boxes.count).enumerated() {
            Vertical.drawPostalDigit(ctx, d, centerX: (boxes[i] + w / 2) * s,
                                     centerY: (top + h / 2) * s, size: fontMM * s)
        }
    }

    // MARK: recipient
    private func drawRecipient(_ ctx: GraphicsContext, _ s: CGFloat) {
        let font = settings.fontName
        drawZip(ctx, recipient.postalCode, boxes: Postcard.zipBoxesX, top: Postcard.zipTop,
                w: Postcard.zipW, h: Postcard.zipH, fontMM: 6.5, s)

        let placement = Postcard.recipientAddressPlacement(recipient, settings: settings)
        for column in placement.columns {
            Vertical.drawTokens(ctx, column.tokens, x: column.x * s, top: column.top * s,
                                fontSize: column.fontSize * s, pitch: column.pitch * s, fontName: font)
        }

        let block = NameBlock(lastName: recipient.lastName, given: recipient.givenNames,
                              honorific: recipient.honorific, summary: settings.familyAbbreviation ? "ご家族様" : nil)
        let addressLeft = placement.left
        let personal = recipient.honorific != "御中" && !recipient.givenNames.isEmpty
        let shiftRight = personal && block.count == 2
        let centerX: CGFloat = shiftRight ? min(58, addressLeft - 10) : 50
        let colRatio: CGFloat = block.count == 2 ? 1.25 : 1.30
        let leftLimit: CGFloat
        let maxWidth: CGFloat
        if personal {
            leftLimit = sender.enabled ? (block.count >= 3 ? 42 : 39) : 12
            maxWidth = max(8, addressLeft - 6 - leftLimit)
        } else {
            maxWidth = sender.enabled ? 32 : 34
            let nameFont = min(8.5, maxWidth / (1 + CGFloat(block.count - 1) * colRatio))
            let blockWidth = nameFont * (1 + CGFloat(block.count - 1) * colRatio)
            let roomLimit = addressLeft - 6 - blockWidth
            let preferredLeft: CGFloat = sender.enabled ? (block.count >= 3 ? 43 : 39) : 12
            leftLimit = sender.enabled ? max(39, min(preferredLeft, roomLimit)) : 12
        }
        drawNames(ctx, s, block, centerX: centerX, top: 30, bottom: 118, maxFont: 8.5,
                  maxWidth: maxWidth, leftLimit: leftLimit,
                  colRatio: colRatio, isSender: false)
    }

    private struct NameBlock {
        struct Member {
            let surname: String?
            let given: String
        }
        let members: [Member]
        let honorific: String
        let summary: String?
        var count: Int { members.count + (summary == nil ? 0 : 1) }

        static func splitRenmei(_ raw: String) -> (surname: String?, given: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(maxSplits: 1, omittingEmptySubsequences: true) { $0 == " " || $0 == "　" }
            if parts.count == 2 {
                return (String(parts[0]), String(parts[1]).trimmingCharacters(in: .whitespaces))
            }
            return (nil, trimmed)
        }

        init(lastName: String, given: [String], honorific: String, summary: String?) {
            self.honorific = honorific
            let trimmedLast = lastName.trimmingCharacters(in: .whitespaces)
            let rawGiven = given.isEmpty ? [""] : given
            if rawGiven.count >= 4, let summary {
                if summary == "ご家族様" && honorific == "様" {
                    self.members = [
                        Member(surname: trimmedLast.isEmpty ? nil : trimmedLast, given: rawGiven[0]),
                        Member(surname: nil, given: "ご家族")
                    ]
                    self.summary = nil
                } else {
                    self.members = [Member(surname: trimmedLast.isEmpty ? nil : trimmedLast, given: rawGiven[0])]
                    self.summary = summary
                }
            } else {
                self.members = rawGiven.enumerated().map { index, entry in
                    if index == 0 {
                        return Member(surname: trimmedLast.isEmpty ? nil : trimmedLast,
                                      given: entry.trimmingCharacters(in: .whitespaces))
                    } else {
                        let (altSurname, name) = Self.splitRenmei(entry)
                        return Member(surname: altSurname, given: name)
                    }
                }
                self.summary = nil
            }
        }
    }

    private func drawNames(_ ctx: GraphicsContext, _ s: CGFloat, _ block: NameBlock,
                           centerX: CGFloat, top: CGFloat, bottom: CGFloat, maxFont: CGFloat,
                           maxWidth: CGFloat, leftLimit: CGFloat, colRatio: CGFloat, isSender: Bool) {
        let font = settings.fontName
        let n = CGFloat(block.count)
        let lastLen = CGFloat(block.members.map { $0.surname?.count ?? 0 }.max() ?? 0)
        let maxGiven = CGFloat(block.members.map(\.given.count).max() ?? 0)
        let honLen = CGFloat(block.honorific.count)
        let summaryLen = CGFloat(block.summary?.count ?? 0)
        let gapLastGiven: CGFloat = lastLen > 0 && maxGiven > 0 ? 0.9 : 0
        let gapGivenHon: CGFloat = honLen > 0 && (lastLen > 0 || maxGiven > 0) ? 0.55 : 0
        let available = bottom - top
        let gaps = gapLastGiven + gapGivenHon
        let fixed = gaps + honLen
        let units = max(lastLen + maxGiven + fixed, lastLen + gapLastGiven + summaryLen)
        guard units > 0 else { return }
        let personal = !isSender && maxGiven > 0 && block.honorific != "御中"
        let givenSlots: CGFloat = maxGiven > 0 ? (n == 1 ? maxGiven : max(maxGiven, 2)) : 0
        let columnGap: CGFloat = 0.62
        var f = personal
            ? min(maxFont, n <= 1 ? maxWidth : max(2.4, (maxWidth - (n - 1) * columnGap) / n))
            : min(maxFont, available / units, maxWidth / (1 + (n - 1) * colRatio))
        let stretchHonorific = honLen > 1

        func height(_ pitch: CGFloat, size: CGFloat) -> CGFloat {
            let honPitch = stretchHonorific ? pitch : size
            let tail = max(maxGiven * pitch + gapGivenHon * size + honLen * honPitch, summaryLen * (isSender ? pitch : size))
            return lastLen * pitch + gapLastGiven * size + tail
        }
        func personalGap(_ size: CGFloat) -> (CGFloat, CGFloat) {
            (lastLen > 0 && givenSlots > 0 ? size * 0.78 : 0, honLen > 0 ? size * 0.08 : 0)
        }
        func personalHeight(_ size: CGFloat, _ sur: CGFloat, _ giv: CGFloat,
                            _ gapLG: CGFloat, _ gapGH: CGFloat) -> CGFloat {
            let tail = max(givenSlots * giv + gapGH + honLen * giv, summaryLen * giv)
            return lastLen * sur + gapLG + tail
        }

        struct PersonalNameLayout {
            var font: CGFloat
            var surnamePitch: CGFloat
            var givenPitch: CGFloat
            var surnameGivenGap: CGFloat
            var givenHonorificGap: CGFloat
            var surnameStart: CGFloat
            var givenSlots: CGFloat
        }

        let surPitch: CGFloat
        let givPitch: CGFloat
        let honPitch: CGFloat
        let gapLG: CGFloat
        let gapGH: CGFloat
        let start: CGFloat
        let slotCount: CGFloat
        if personal {
            let surnameStart: CGFloat = n >= 4 ? 30 : 35
            let windowBottom: CGFloat = n <= 3 ? 116 : 118
            let room = windowBottom - surnameStart
            func targets(_ size: CGFloat) -> (CGFloat, CGFloat) {
                let sur = min(11.0, size * 1.30)
                let giv = min(15.8, max(size * 1.78, sur * 1.34))
                return (sur, giv)
            }
            func squeeze(_ size: CGFloat, _ sur: inout CGFloat, _ giv: inout CGFloat) {
                let gap = personalGap(size)
                let minSur = size * 1.14
                let minGiv = size * 1.36
                while personalHeight(size, sur, giv, gap.0, gap.1) > room && sur > minSur + 0.05 {
                    sur = max(minSur, sur - 0.1)
                }
                while personalHeight(size, sur, giv, gap.0, gap.1) > room && giv > minGiv + 0.05 {
                    giv = max(minGiv, giv - 0.1)
                }
                while personalHeight(size, sur, giv, gap.0, gap.1) > room && (giv > size * 1.08 || sur > size * 1.05) {
                    if giv > size * 1.08 { giv = max(size * 1.08, giv - 0.1) }
                    else { sur = max(size * 1.05, sur - 0.1) }
                }
            }
            var (sur, giv) = targets(f)
            squeeze(f, &sur, &giv)
            while personalHeight(f, sur, giv, personalGap(f).0, personalGap(f).1) > room && f > 2.6 {
                f -= 0.1
                (sur, giv) = targets(f)
                squeeze(f, &sur, &giv)
            }
            var gap = personalGap(f)
            var slack = room - personalHeight(f, sur, giv, gap.0, gap.1)
            let maxGapGH = n >= 4 ? f * 0.45 : f
            let maxGapLG = n >= 4 ? f * 1.15 : f
            if slack > 0, honLen > 0 {
                let add = min(slack, max(0, maxGapGH - gap.1))
                gap.1 += add
                slack -= add
            }
            if slack > 0, lastLen > 0, givenSlots > 0 {
                let add = min(slack, max(0, maxGapLG - gap.0))
                gap.0 += add
                slack -= add
            }
            if n >= 4, slack > 0.4 {
                let maxSur: CGFloat = min(14.0, f * 2.05)
                let maxGiv: CGFloat = min(14.5, f * 2.10)
                let surRoom = max(0, maxSur - sur)
                let givRoom = max(0, maxGiv - giv)
                let need = lastLen * surRoom + (givenSlots + honLen) * givRoom
                if need > 0 {
                    let ratio = min(1.0, slack / need)
                    sur += surRoom * ratio
                    giv += givRoom * ratio
                }
            }
            let layout = PersonalNameLayout(
                font: f, surnamePitch: sur, givenPitch: giv,
                surnameGivenGap: gap.0, givenHonorificGap: gap.1,
                surnameStart: surnameStart, givenSlots: givenSlots)
            surPitch = layout.surnamePitch
            givPitch = layout.givenPitch
            honPitch = layout.givenPitch
            gapLG = layout.surnameGivenGap
            gapGH = layout.givenHonorificGap
            start = layout.surnameStart
            slotCount = layout.givenSlots
        } else {
            let p: CGFloat
            if !isSender && n >= 3 {
                p = min(f * (n >= 4 ? 2.0 : 1.6), (available - fixed * f) / (lastLen + maxGiven))
            } else {
                let short = lastLen <= 1 && maxGiven <= 1
                let cap = f * (isSender ? (short ? 1.55 : 2.1) : (short ? 1.22 : 1.42))
                let fit = (available - gaps * f) / max(1, lastLen + maxGiven + (stretchHonorific ? honLen : 0))
                let stretched = min(cap, fit)
                p = stretched >= f && height(stretched, size: f) <= available ? stretched : (height(f * 1.04, size: f) <= available ? f * 1.04 : f)
            }
            surPitch = p
            givPitch = p
            honPitch = stretchHonorific ? p : f
            gapLG = gapLastGiven * f
            gapGH = gapGivenHon * f
            let balance: CGFloat = isSender ? 0.88 : 0.28
            start = top + max(0, available - height(p, size: f)) * balance
            slotCount = maxGiven
        }
        let colGap = personal ? f + columnGap : f * colRatio
        let span = (n - 1) * colGap
        let firstX = max(centerX + span / 2, leftLimit + span + f / 2)
        let givenTop = start + lastLen * surPitch + gapLG
        let honTop = givenTop + slotCount * givPitch + gapGH
        for (i, member) in block.members.enumerated() {
            let x = (firstX - CGFloat(i) * colGap) * s
            if let surname = member.surname, !surname.isEmpty {
                let sLen = CGFloat(surname.count)
                let surFirstCenter = start + surPitch / 2
                let surLastCenter = surFirstCenter + (lastLen - 1) * surPitch
                if sLen < lastLen && sLen > 1 && settings.nameAlign == .justify {
                    let step = (surLastCenter - surFirstCenter) / (sLen - 1)
                    for (k, ch) in surname.enumerated() {
                        Vertical.drawGlyph(ctx, ch, x: x, centerY: (surFirstCenter + CGFloat(k) * step) * s,
                                           fontSize: f * s, fontName: font)
                    }
                } else if sLen == 1 && lastLen > 1 && settings.singleCharPosition == .center, let ch = surname.first {
                    Vertical.drawGlyph(ctx, ch, x: x, centerY: (surFirstCenter + surLastCenter) / 2 * s,
                                       fontSize: f * s, fontName: font)
                } else {
                    Vertical.drawColumn(ctx, surname, x: x, top: start * s, fontSize: f * s, pitch: surPitch * s, fontName: font)
                }
            }
            let name = member.given
            let len = CGFloat(name.count)
            let firstCenter = givenTop + givPitch / 2
            let lastCenter = firstCenter + (slotCount - 1) * givPitch
            if len < slotCount && len > 1 && settings.nameAlign == .justify {
                let step = (lastCenter - firstCenter) / (len - 1)
                for (k, ch) in name.enumerated() {
                    Vertical.drawGlyph(ctx, ch, x: x, centerY: (firstCenter + CGFloat(k) * step) * s,
                                       fontSize: f * s, fontName: font)
                }
            } else if len == 1 && slotCount > 1 && settings.singleCharPosition == .center, let ch = name.first {
                Vertical.drawGlyph(ctx, ch, x: x, centerY: (firstCenter + lastCenter) / 2 * s,
                                   fontSize: f * s, fontName: font)
            } else {
                Vertical.drawColumn(ctx, name, x: x, top: givenTop * s, fontSize: f * s, pitch: givPitch * s, fontName: font)
            }
            Vertical.drawColumn(ctx, block.honorific, x: x, top: honTop * s,
                                fontSize: f * s, pitch: honPitch * s, fontName: font)
        }
        if let summary = block.summary {
            if isSender {
                Vertical.drawColumn(ctx, summary, x: (firstX - colGap) * s, top: givenTop * s,
                                    fontSize: f * s, pitch: givPitch * s, fontName: font)
            } else {
                let targetLastCenter = honLen > 0
                    ? honTop + (honLen - 0.5) * honPitch
                    : givenTop + (slotCount - 0.5) * givPitch
                let givenFirstCenter = givenTop + 0.5 * givPitch
                let summaryPitch = summaryLen > 1
                    ? max(f, (targetLastCenter - givenFirstCenter) / (summaryLen - 1))
                    : f
                let y = targetLastCenter - (summaryLen - 0.5) * summaryPitch
                Vertical.drawColumn(ctx, summary, x: (firstX - colGap) * s, top: y * s,
                                    fontSize: f * s, pitch: summaryPitch * s, fontName: font)
            }
        }
    }

    // MARK: sender
    private func drawSender(_ ctx: GraphicsContext, _ s: CGFloat) {
        drawZip(ctx, sender.postalCode, boxes: Postcard.senderZipX, top: Postcard.senderZipTop,
                w: Postcard.senderZipW, h: Postcard.senderZipH, fontMM: 4.5, s)
        let block = NameBlock(lastName: sender.lastName, given: sender.givenNames.map(\.text).filter { !$0.isEmpty },
                              honorific: "", summary: settings.senderFamilyAbbreviation ? "家族一同" : nil)
        let large = block.count >= 3
        drawNames(ctx, s, block, centerX: large ? 14.2 : (block.count == 2 ? 14 : 17),
                  top: 80, bottom: Postcard.senderBottom, maxFont: 3.6, maxWidth: large ? 17.5 : 16,
                  leftLimit: 5.5, colRatio: large ? 1.05 : 1.35, isSender: true)

        let shift = Postcard.senderShift(for: block.count)
        let address = Vertical.tokenizeAddress(sender.address1, digits: settings.addressDigits)
        let building = Vertical.tokenizeAddress(sender.address2, digits: settings.addressDigits)
        let columns = building.isEmpty ? Vertical.splitAddress(address, maxPerColumn: 14) : [address, building]
        let top: CGFloat = 68, bottom = Postcard.senderBottom
        let f = min(3.4, (bottom - top) / max(1, Vertical.tokenUnits(columns[0])))
        Vertical.drawTokens(ctx, columns[0], x: (32 + shift) * s, top: top * s,
                            fontSize: f * s, pitch: f * s, fontName: settings.fontName)
        if columns.count == 2 {
            let y = top + f * 2
            let size = min(f, (bottom - y) / max(1, Vertical.tokenUnits(columns[1])))
            Vertical.drawTokens(ctx, columns[1], x: (27.5 + shift) * s, top: y * s,
                                fontSize: size * s, pitch: size * s, fontName: settings.fontName)
        }
    }
}
