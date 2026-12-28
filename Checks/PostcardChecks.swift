import AppKit
import CoreText
import PDFKit

@main
enum PostcardChecks {
    static let longAddress = "架空見県見本市架空区新見本駅前通町1-12-34"

    static func checkFonts() throws {
        let fonts = PrintSettings.availableFonts()
        precondition(!fonts.isEmpty && fonts.allSatisfy { PrintSettings.isFontInstalled($0.id) })

        let start = ContinuousClock.now
        let yuMincho = Vertical.resolveFont("YuMincho", size: 12)
        precondition(start.duration(to: .now) < .seconds(1), "YuMincho lookup stalled")
        if !PrintSettings.isFontInstalled("YuMincho"), PrintSettings.isFontInstalled("HiraMinProN-W3") {
            precondition((CTFontCopyPostScriptName(yuMincho) as String) == "HiraMinProN-W3")
        }

        let sans = CTFontCopyPostScriptName(Vertical.resolveFont("Hiragino Sans", size: 12)) as String
        precondition(sans != "HiraginoSans-W0")
        if PrintSettings.isFontInstalled("HiraginoSans-W3") {
            let data = Data(#"{"fontName":"Hiragino Sans"}"#.utf8)
            let legacy = try JSONDecoder().decode(PrintSettings.self, from: data)
            precondition(sans == "HiraginoSans-W3" && legacy.fontName == sans)
            precondition(fonts.filter { $0.label == "ヒラギノ角ゴ" }.map(\.id) == [sans])
        }
    }

    static func checkAddresses() throws {
        let legacy = try JSONDecoder().decode(PrintSettings.self, from: Data("{}".utf8))
        precondition(legacy.addressDigits == .kanji)
        for (address, expected) in [
            ("1丁目10番20号", "一丁目十番二十号"),
            ("3丁目12番5号", "三丁目十二番五号"),
            ("10階", "十階"),
            ("１２丁目３４号", "十二丁目三十四号"),
            ("01番地", "〇一番地"),
            ("20号室", "二〇号室"),
            ("101号室", "一〇一号室")
        ] {
            precondition(Vertical.tokenizeAddress(address) == expected.map(Vertical.Token.glyph), address)
        }
        precondition(Vertical.tokenizeAddress("Hills A棟") == [
            .rotatedLatin("Hills"), .space(0.45), .glyph("A"), .glyph("棟")
        ])
        precondition(Vertical.tokenizeAddress("1-12-34") == [
            .glyph("一"), .hyphen, .glyph("一"), .glyph("二"), .hyphen, .glyph("三"), .glyph("四")
        ])
        let pairs: [Vertical.Token] = [.glyph("1"), .hyphen, .tatechuyoko("12"), .hyphen, .tatechuyoko("34")]
        precondition(Vertical.tokenizeAddress("1-12-34", digits: .tatechuyoko) == pairs)
        precondition(Vertical.tokenizeAddress("１－1２−３4", digits: .tatechuyoko) == pairs)
        precondition(Vertical.tokenizeAddress("101号室", digits: .tatechuyoko) == [
            .glyph("1"), .glyph("0"), .glyph("1"), .glyph("号"), .glyph("室")
        ])
        precondition(Vertical.tokenizeAddress("コーポ1-2") == [
            .glyph("コ"), .glyph("ー"), .glyph("ポ"), .glyph("一"), .hyphen, .glyph("二")
        ])
        let tokens = Vertical.tokenizeAddress(longAddress)
        precondition(tokens.count == 24)
        precondition(Vertical.splitAddress(tokens, maxPerColumn: 18) == [
            Vertical.tokenizeAddress("架空見県見本市架空区新見本駅前通町"), Vertical.tokenizeAddress("1-12-34")
        ])
        let building = Vertical.tokenizeAddress("コーポ桜101号室")
        let fitted = Vertical.addressColumns(tokens, building: building, maxPerColumn: 18, singleColumnLimit: 34)
        precondition(fitted.separateBuilding && fitted.columns == [tokens])
        let overflow = Vertical.tokenizeAddress(String(repeating: "東", count: 40))
        let packed = Vertical.addressColumns(overflow, building: building, maxPerColumn: 18, singleColumnLimit: 34)
        precondition(!packed.separateBuilding && packed.columns.count == 2)
        precondition(packed.columns[1].suffix(building.count) == building[...])
        try checkAddressFit()
    }

    // Made-up addresses, longer than most, that used to run past the old 128 mm bottom.
    static let longMadeUpAddress = "架空都西見本郡架の空町大字見本字三見本架空1-2-3"
    static let longMadeUpBuilding = "グランドメゾン日の出ガーデンテラス東棟1203号室"

    static func checkAddressFit() throws {
        let bottom = Postcard.recipientAddressBottom
        precondition(bottom <= Postcard.printedBandTop - 1, "Address bottom must stay 1 mm above the printed band")
        func place(_ address: String, _ building: String) -> Vertical.AddressPlacement {
            Vertical.recipientAddress(Vertical.tokenizeAddress(address), building: Vertical.tokenizeAddress(building),
                                      x: Postcard.recipientAddressX, top: Postcard.recipientAddressTop, bottom: bottom)
        }
        func assertClear(_ placement: Vertical.AddressPlacement, _ label: String) {
            for column in placement.columns {
                precondition(column.top >= Postcard.recipientAddressTop - 0.01, "\(label): address starts above 26 mm")
                precondition(column.bottom <= bottom + 0.01, "\(label): address runs into the printed band (\(column.bottom) mm)")
                precondition(column.x - column.fontSize / 2 > 40, "\(label): address column too far left")
            }
        }

        let short = place("架空県見本市見本町1-1", "")
        assertClear(short, "short")
        precondition(short.columns.count == 1 && short.fontSize == Vertical.addressMaxFont && !short.isCramped,
                     "A short address should keep one full-size column")

        // A long street address with a building: the building goes to the second column, nothing is cramped.
        let long = place(longMadeUpAddress, longMadeUpBuilding)
        assertClear(long, "long")
        precondition(long.columns.count == 2 && long.columns[1].tokens == Vertical.tokenizeAddress(longMadeUpBuilding),
                     "The building should be the second column")
        precondition(!long.isCramped && long.fontSize >= Vertical.addressComfortFont, "Long address should not need a warning")

        // A street address too long for one column wraps into two, not inside the 番地, with the building last.
        let wrappedBuilding = Vertical.tokenizeAddress("さくら館205号室")
        let wrapped = place("架空道見本市架空区東一条北十三丁目見本公園前サンプル通り1-2-3", "さくら館205号室")
        assertClear(wrapped, "wrapped")
        precondition(wrapped.columns.count == 2 && !wrapped.isCramped, "Wrapped address should use two readable columns")
        precondition(wrapped.columns[1].tokens.suffix(wrappedBuilding.count) == wrappedBuilding[...],
                     "The building should end the second column")
        func numberish(_ token: Vertical.Token?) -> Bool { token.map { $0.isDigit || $0 == .hyphen } ?? false }
        precondition(!(numberish(wrapped.columns[0].tokens.last) && numberish(wrapped.columns[1].tokens.first)),
                     "Wrapped address broke inside the 番地")

        // Far too long: shrink below the usual minimum rather than cross the band, and say so.
        let extreme = place(String(repeating: "東", count: 50), "コーポ桜101号室")
        assertClear(extreme, "extreme")
        precondition(extreme.columns.count == 2 && extreme.isCramped, "Overlong address should be flagged")

        let building = place("架空県見本市見本町1-1", String(repeating: "館", count: 40))
        assertClear(building, "long building")
        precondition(building.isCramped, "Overlong building name should be flagged")

        var card = Recipient.sample
        card.address1 = longMadeUpAddress
        card.address2 = longMadeUpBuilding
        precondition(Postcard.addressWarning(card, settings: PrintSettings()) == nil)
        card.address1 = String(repeating: "東", count: 50)
        card.address2 = "コーポ桜101号室"
        precondition(Postcard.addressWarning(card, settings: PrintSettings()) != nil)
        print("recipient address: long addresses stay above the \(Postcard.printedBandTop) mm printed band")
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        try checkFonts()
        try checkAddresses()
        var cards: [Recipient] = []
        var senders: [UUID: Sender] = [:]
        for count in [1, 2, 3, 5] {
            var card = Recipient.sample
            card.id = UUID()
            card.postalCode = "1234567"
            cards.append(card)
            let names = ["一郎", "美咲", "葵", "健太", "春"].prefix(count)
            let json = try JSONSerialization.data(withJSONObject: ["givenNames": Array(names)])
            var sender = try JSONDecoder().decode(Sender.self, from: json)
            sender.lastName = "田中"
            sender.postalCode = "7654321"
            sender.address1 = "架空県見本市架空町東1-2-3"
            sender.address2 = "サンプルマンション101号室"
            senders[card.id] = sender
        }
        let data = Printer.makePDF(cards, senderFor: { senders[$0.id]! }, settings: PrintSettings())
        guard let doc = PDFDocument(data: data), doc.pageCount == cards.count else { fatalError("Invalid PDF") }
        @MainActor func append(_ card: Recipient, _ sender: Sender, _ settings: PrintSettings) {
            let pdf = Printer.makePDF([card], senderFor: { _ in sender }, settings: settings)
            guard let extra = PDFDocument(data: pdf), let page = extra.page(at: 0) else { fatalError("Missing page") }
            doc.insert(page, at: doc.pageCount)
        }
        var card = cards[0]
        var sender = senders[card.id]!
        var settings = PrintSettings()
        settings.nameAlign = .justify
        card.firstName = "健太郎"
        card.renmei = [GivenName("健郎"), GivenName("葵"), GivenName("花子")]
        append(card, sender, settings)

        card.firstName = "太郎"
        card.honorific = "先生"
        sender.givenNames = [GivenName("一郎"), GivenName("美咲"), GivenName("葵"), GivenName("春")]
        settings.familyAbbreviation = true
        settings.senderFamilyAbbreviation = true
        append(card, sender, settings)

        card.lastName = "株式会社サンプル"
        card.firstName = ""
        card.renmei = []
        card.honorific = "御中"
        sender.enabled = false
        append(card, sender, PrintSettings())

        card = cards[0]
        card.address1 = longAddress
        card.address2 = "コーポ桜101号室"
        sender = senders[card.id]!
        sender.address1 = "架空県見本市架空町東一1-2-3"
        sender.address2 = ""
        settings = PrintSettings()
        settings.addressDigits = .tatechuyoko
        append(card, sender, settings)

        card.address1 = "架空区見本1丁目10番20号"
        card.address2 = "Hills A棟 20号室"
        append(card, sender, PrintSettings())

        card.address1 = longMadeUpAddress
        card.address2 = longMadeUpBuilding
        append(card, sender, PrintSettings())

        card.address1 = String(repeating: "東", count: 50)
        card.address2 = "コーポ桜101号室"
        append(card, sender, PrintSettings())

        guard let output = doc.dataRepresentation(), let rendered = PDFDocument(data: output),
              rendered.pageCount == 11 else { fatalError("Invalid combined PDF") }
        for i in 0..<rendered.pageCount {
            guard let page = rendered.page(at: i)?.pageRef else { fatalError("Missing page") }
            checkInk(page, number: i + 1)
        }
        if CommandLine.arguments.count == 2 {
            try output.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .withoutOverwriting)
        }
        try checkNameBalance()
        try checkPrintViewMargins()
        print("\(rendered.pageCount) postcard pages: postal codes, margins, names and addresses passed")
    }

    @MainActor static func checkPrintViewMargins() throws {
        let mmToPt = Postcard.mmToPt
        let sizePt = Postcard.sizePt
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: sizePt)
        let ctx = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(CGRect(x: 44.3 * mmToPt, y: (148.0 - 12.0 - 8.0) * mmToPt, width: 5.7 * mmToPt, height: 8.0 * mmToPt))
        ctx.endPDFPage()
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data) else { fatalError("Failed to create PDF") }

        var margins = PMPaperMargins(top: 4.0 * mmToPt, left: 3.0 * mmToPt, bottom: 5.0 * mmToPt, right: 3.0 * mmToPt)
        var paper: PMPaper?
        precondition(PMPaperCreateCustom(nil, "jpn_hagaki_check" as CFString, "Hagaki Check" as CFString,
                                         sizePt.width, sizePt.height, &margins, &paper) == noErr)
        var pf: PMPageFormat?
        precondition(PMCreatePageFormatWithPMPaper(&pf, paper!) == noErr)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        precondition(PMCopyPageFormat(pf!, OpaquePointer(info.pmPageFormat())) == noErr)
        info.updateFromPMPageFormat()

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("postcard-print-check-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: outURL) }
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outURL

        let op = NSPrintOperation(view: PostcardPrintView(doc: doc, cardSize: sizePt), printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.run()

        guard let outDoc = PDFDocument(url: outURL), let page = outDoc.page(at: 0) else {
            fatalError("Failed to read printed PDF")
        }
        let img = page.thumbnail(of: CGSize(width: 1000, height: 1480), for: .mediaBox)
        let rep = NSBitmapImageRep(cgImage: img.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        var minX = rep.pixelsWide, minY = rep.pixelsHigh
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                if let c = rep.colorAt(x: x, y: y), c.redComponent < 0.5 {
                    if x < minX { minX = x }
                    if y < minY { minY = y }
                }
            }
        }
        let leftMM = Double(minX) / 10.0
        let topMM = Double(minY) / 10.0
        precondition(abs(leftMM - 44.3) <= 0.3 && abs(topMM - 12.0) <= 0.3,
                     "PostcardPrintView shifted by hardware margins: (\(leftMM), \(topMM))mm")

        let cleanInfo = Printer.makeHagakiPrintInfo()
        var duplex: PMDuplexMode = 0
        precondition(PMGetDuplex(OpaquePointer(cleanInfo.pmPrintSettings()), &duplex) == noErr
                     && duplex == PMDuplexMode(kPMDuplexNone),
                     "makeHagakiPrintInfo should force single-sided printing")
        var scale: Double = 0
        precondition(PMGetScale(OpaquePointer(cleanInfo.pmPageFormat()), &scale) == noErr
                     && abs(scale - 100.0) < 0.01,
                     "makeHagakiPrintInfo should force 100% scale")

        print("PostcardPrintView margins: physical (\(leftMM), \(topMM))mm matches (44.3, 12.0)mm; simplex/100% OK")
    }

    @MainActor static func checkNameBalance() throws {
        var sender = Sender()
        sender.enabled = false
        func ink(_ last: String, _ first: String) -> (surname: Int, honorific: Int) {
            nameInk(page(last: last, first: first, sender: sender))
        }
        let minamiTaro = ink("南", "太郎")
        let minamiKaoru = ink("南", "薫")
        let yamadaTaro = ink("山田", "太郎")
        let yamadaKaoru = ink("山田", "薫")
        let igarashi = ink("五十嵐", "友哉")
        precondition(abs(minamiTaro.surname - minamiKaoru.surname) <= 15, "南太郎 and 南薫 surname starts differ by more than 1.5 mm")
        precondition(abs(minamiTaro.honorific - minamiKaoru.honorific) <= 15, "南太郎 and 南薫 様 bottoms differ by more than 1.5 mm")
        precondition(abs(yamadaTaro.surname - yamadaKaoru.surname) <= 15, "山田太郎 and 山田薫 surname starts differ by more than 1.5 mm")
        precondition(abs(yamadaTaro.honorific - yamadaKaoru.honorific) <= 15, "山田太郎 and 山田薫 様 bottoms differ by more than 1.5 mm")
        precondition(minamiKaoru.surname < 450, "南薫 surname still starts in the old compact bottom cluster")
        precondition(minamiKaoru.honorific < 1160, "南薫 様 extends past the 116 mm layout bottom")
        precondition(abs(minamiKaoru.honorific - minamiTaro.honorific) <= 15, "南薫 様 bottom does not match 南太郎")
        precondition(abs(yamadaTaro.surname - igarashi.surname) <= 15, "山田太郎 and 五十嵐友哉 surname starts differ by more than 1.5 mm")
        let taroBands = nameBands(page(last: "南", first: "太郎", sender: sender))
        let kaoruBands = nameBands(page(last: "南", first: "薫", sender: sender))
        precondition(taroBands.count == 4, "南太郎 should show 南, 太, 郎, and 様")
        precondition(kaoruBands.count == 3, "南薫 should show 南, 薫, and 様")
        let taroMid = (taroBands[1].top + taroBands[2].bottom) / 2
        let kaoruMid = (kaoruBands[1].top + kaoruBands[1].bottom) / 2
        precondition(abs(taroMid - kaoruMid) <= 15, "南薫 is not centered in the 太郎 band")
        print("recipient name balance: surname starts and 様 bottoms agree")
    }

    @MainActor static func page(last: String, first: String, sender: Sender) -> CGPDFPage {
        var card = Recipient.sample
        card.lastName = last
        card.firstName = first
        card.renmei = []
        card.postalCode = "1234567"
        card.address1 = "架空県見本市見本町1-1"
        card.address2 = ""
        let data = Printer.makePDF([card], senderFor: { _ in sender }, settings: PrintSettings())
        guard let page = PDFDocument(data: data)?.page(at: 0)?.pageRef else { fatalError("Missing name page") }
        return page
    }

    static func nameInk(_ page: CGPDFPage) -> (surname: Int, honorific: Int) {
        let bands = nameBands(page)
        guard let surname = bands.first?.top, let honorific = bands.last?.bottom else { fatalError("Missing recipient name ink") }
        return (surname, honorific)
    }

    static func nameBands(_ page: CGPDFPage) -> [(top: Int, bottom: Int)] {
        let box = page.getBoxRect(.mediaBox)
        let ctx = CGContext(data: nil, width: 1000, height: 1480, bitsPerComponent: 8, bytesPerRow: 1000,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1480))
        ctx.scaleBy(x: 1000 / box.width, y: 1480 / box.height)
        ctx.drawPDFPage(page)
        ctx.flush()
        let stride = ctx.bytesPerRow
        defer { withExtendedLifetime(ctx) {} }
        let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func hasInk(_ columns: Range<Int>, _ rows: Range<Int>) -> Bool {
            for y in rows {
                for x in columns where pixels[y * stride + x] < 150 { return true }
            }
            return false
        }
        var bands: [(top: Int, bottom: Int)] = []
        var start: Int?
        var empty = 0
        for y in 300..<1200 {
            if hasInk(500..<640, y..<(y + 1)) {
                if start == nil { start = y }
                empty = 0
            } else if let top = start {
                empty += 1
                if empty >= 8 {
                    let bottom = y - empty
                    if bottom - top + 1 >= 8 { bands.append((top, bottom)) }
                    start = nil
                    empty = 0
                }
            }
        }
        if let top = start { bands.append((top, 1199)) }
        return bands
    }

    // The PDF origin is bottom-left, but the bitmap's first scanline is the top of the page.
    static func checkInk(_ page: CGPDFPage, number: Int) {
        let box = page.getBoxRect(.mediaBox)
        precondition(abs(box.width * 25.4 / 72 - 100) < 0.01 && abs(box.height * 25.4 / 72 - 148) < 0.01)
        let ctx = CGContext(data: nil, width: 1000, height: 1480, bitsPerComponent: 8, bytesPerRow: 1000,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1480))
        ctx.scaleBy(x: 1000 / box.width, y: 1480 / box.height)
        ctx.drawPDFPage(page)
        ctx.flush()
        let stride = ctx.bytesPerRow
        defer { withExtendedLifetime(ctx) {} }
        let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func hasInk(_ columns: Range<Int>, _ rows: Range<Int>) -> Bool {
            for y in rows {
                for x in columns where pixels[y * stride + x] < 150 { return true }
            }
            return false
        }
        for x in [443, 513, 583, 659, 727, 795, 863] {
            precondition(hasInk(x+5..<x+52, 125..<195), "Missing recipient digit")
            precondition(!hasInk(x..<x+57, 118..<123), "Printed guide or digit out of bounds")
            let rows = (120..<200).filter { hasInk(x..<x+57, $0..<($0 + 1)) }
            guard let top = rows.first, let bottom = rows.last else { fatalError("Missing recipient digit") }
            precondition(abs((160 - top) - (bottom - 160)) <= 6, "Recipient digit off center")
        }
        // Stamp, postmark and the lottery band right of the sender postal boxes stay free of ink.
        for area in Postcard.printedAreas {
            let left = area.minY >= Postcard.printedBandTop ? 350 : Int(area.minX * 10)
            let columns = left..<min(1000, Int(area.maxX * 10))
            let rows = Int(area.minY * 10)..<min(1480, Int(area.maxY * 10))
            precondition(!hasInk(columns, rows), "Page \(number): ink inside the printed area \(area)")
        }
        if number == 7 {
            precondition(!hasInk(0..<390, 680..<1300), "Disabled sender printed")
            precondition(hasInk(460..<540, 310..<960) && !hasInk(545..<700, 310..<960), "Organization off center")
            precondition(!hasInk(460..<540, 975..<1005) && hasInk(460..<540, 1015..<1060), "Incorrect 御中 gap")
            return
        }
        for x in [55, 95, 135, 185, 225, 265, 305] {
            precondition(hasInk(x+3..<x+37, 1228..<1287), "Missing sender digit")
        }
        precondition(!hasInk(0..<390, 1205..<1225), "Sender crosses into postal boxes")
        func inkEdges(_ columns: Range<Int>, _ rows: Range<Int>) -> (Int, Int)? {
            var left: Int?, right: Int?
            for x in columns {
                if hasInk(x..<(x + 1), rows) {
                    if left == nil { left = x }
                    right = x
                }
            }
            if let left, let right { return (left, right) }
            return nil
        }
        if number == 1 {
            func tallestGlyph(_ columns: Range<Int>, _ rows: Range<Int>) -> Int {
                var best = 0, run = 0
                for y in rows {
                    if hasInk(columns, y..<(y + 1)) {
                        run += 1
                        best = max(best, run)
                    } else {
                        run = 0
                    }
                }
                guard best > 0 else { fatalError("Missing name ink") }
                return best
            }
            let senderName = tallestGlyph(110..<190, 800..<1200)
            let recipientName = tallestGlyph(520..<610, 300..<1000)
            precondition(senderName <= 40, "One sender name is taller than 4.0 mm")
            precondition(senderName * 2 < recipientName, "One sender name is too close to the recipient name size")
        }
        switch number {
        case 2, 3, 4, 6:
            let split = number == 3 || number == 4 ? 270 : 240
            guard let names = inkEdges(0..<split, 800..<1200),
                  let address = inkEdges(split..<390, 680..<1200) else { fatalError("Missing sender name or address") }
            precondition(names.0 >= 55, "Sender names left the postal-code span")
            precondition(address.0 - names.1 >= 45, "Sender names too close to the sender address")
        default: break
        }
        switch number {
        case 3, 4:
            precondition(!hasInk(0..<50, 800..<1200), "Sender too close to left edge")
            precondition(hasInk(50..<110, 800..<1200), "Missing leftmost name")
            precondition(hasInk(320..<355, 680..<1200), "Sender address was not shifted")
            guard let recipient = inkEdges(370..<720, 300..<1180) else { fatalError("Missing recipient name") }
            precondition(recipient.0 - 349 >= 70, "Recipient names too close to the sender address")
        case 5:
            // Identical first/last characters isolate spacing from differences in glyph shapes.
            func bounds(_ columns: Range<Int>) -> (top: Int, bottom: Int) {
                let rows = (560..<1040).filter { hasInk(columns, $0..<($0 + 1)) }
                guard let top = rows.first, let bottom = rows.last else { fatalError("Missing given name") }
                return (top, bottom)
            }
            let first = bounds(640..<715), second = bounds(555..<630)
            precondition(abs(first.top - second.top) <= 8 && abs(first.bottom - second.bottom) <= 8,
                         "Justified names differ by more than 0.8 mm")
        case 6:
            // ご家族様 ends on the same baseline as the head of household's 様, not at the given-name top.
            func inkRows(_ columns: Range<Int>) -> [Int] { (300..<1300).filter { hasInk(columns, $0..<($0 + 1)) } }
            let summary = inkRows(480..<575), head = inkRows(580..<680)
            precondition(!summary.isEmpty && !head.isEmpty && abs(summary.last! - head.last!) <= 10
                         && summary.first! > head.first!, "Misplaced ご家族様")
            precondition(hasInk(85..<140, 1135..<1200), "Missing 家族一同")
        case 8:
            precondition(hasInk(865..<920, 270..<1150) && hasInk(800..<855, 780..<1150), "Missing address or building")
            precondition(!hasInk(700..<795, 260..<1210), "Address used a third column")
            precondition(hasInk(868..<890, 850..<890) && hasInk(894..<912, 850..<890), "Missing horizontal pair")
            precondition(hasInk(303..<337, 680..<1150) && hasInk(258..<292, 750..<1000), "Sender not wrapped")
        case 10, 11:
            precondition(hasInk(860..<925, 260..<500), "Missing long recipient address")
            precondition(!hasInk(600..<1000, 1220..<1480), "Long recipient address ran into the printed band")
            precondition(!hasInk(700..<760, 260..<1215), "Long address used a third column")
        case 9:
            // Hills spans the column vertically, followed by a separate upright A.
            precondition(hasInk(805..<845, 505..<550) && hasInk(805..<845, 585..<630), "Missing rotated Hills")
            precondition(hasInk(805..<845, 665..<705), "Missing A")
        default: break
        }
    }
}
