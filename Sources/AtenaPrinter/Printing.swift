import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// Printing and PDF output.
///
/// SwiftUI's Canvas does not draw through NSView's print path (pages come out blank),
/// so we first render a vector PDF with ImageRenderer (one 100×148mm page per card)
/// and then print or save that PDF.
enum Printer {
    @MainActor
    static func makePDF(_ cards: [Recipient], senderFor: (Recipient) -> Sender, settings: PrintSettings) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: Postcard.sizePt)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for card in cards {
            let view = PostcardView(recipient: card, sender: senderFor(card), settings: settings, forPrint: true)
                .frame(width: Postcard.sizePt.width, height: Postcard.sizePt.height)
            let renderer = ImageRenderer(content: view)
            renderer.proposedSize = ProposedViewSize(Postcard.sizePt)
            ctx.beginPDFPage(nil)
            renderer.render { _, draw in draw(ctx) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    @MainActor
    static func print(_ cards: [Recipient], senderFor: (Recipient) -> Sender, settings: PrintSettings) {
        guard !cards.isEmpty,
              let doc = PDFDocument(data: makePDF(cards, senderFor: senderFor, settings: settings)) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.paperSize = Postcard.sizePt
        info.orientation = .portrait
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        op.jobTitle = "宛名印刷 (\(cards.count)枚)"
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    /// Ask for a file name, then write one PDF page per card (100×148mm).
    @MainActor
    static func exportPDF(_ cards: [Recipient], senderFor: (Recipient) -> Sender, settings: PrintSettings) {
        guard !cards.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "宛名_\(cards.count)枚.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? makePDF(cards, senderFor: senderFor, settings: settings).write(to: url, options: .atomic)
    }
}
