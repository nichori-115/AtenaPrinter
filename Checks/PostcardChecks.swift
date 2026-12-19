import AppKit
import PDFKit

@main
enum PostcardChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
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
            sender.address1 = "東京都千代田区丸の内1-2-3"
            sender.address2 = "サンプルマンション101号室"
            senders[card.id] = sender
        }
        let data = Printer.makePDF(cards, senderFor: { senders[$0.id]! }, settings: PrintSettings())
        guard let doc = PDFDocument(data: data), doc.pageCount == cards.count else { fatalError("Invalid PDF") }
        for i in cards.indices {
            guard let page = doc.page(at: i)?.pageRef else { fatalError("Missing page") }
            checkInk(page, largeFamily: i >= 2)
        }
        if CommandLine.arguments.count == 2 {
            try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .withoutOverwriting)
        }
        print("4 postcard pages: paper size, both postal codes and sender margins passed")
    }

    // The PDF origin is bottom-left, but the bitmap's first scanline is the top of the page.
    static func checkInk(_ page: CGPDFPage, largeFamily: Bool) {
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
        }
        for x in [55, 95, 135, 185, 225, 265, 305] {
            precondition(hasInk(x+3..<x+37, 1228..<1287), "Missing sender digit")
        }
        precondition(!hasInk(0..<390, 1205..<1225), "Sender crosses into postal boxes")
        if largeFamily {
            precondition(!hasInk(0..<98, 800..<1200), "Sender too close to left edge")
            precondition(hasInk(100..<150, 800..<1200), "Missing leftmost name")
            precondition(hasInk(335..<370, 680..<1200), "Sender address was not shifted")
        }
    }
}
