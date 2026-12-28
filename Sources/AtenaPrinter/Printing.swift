import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// Draws each 100×148mm PDF page anchored to the physical paper top-left corner,
/// bypassing PDFKit's internal PDFPrintView offset by imageablePageBounds.
final class PostcardPrintView: NSView {
    let doc: PDFDocument
    let cardSize: CGSize

    init(doc: PDFDocument, cardSize: CGSize = Postcard.sizePt) {
        self.doc = doc
        self.cardSize = cardSize
        let count = CGFloat(max(1, doc.pageCount))
        super.init(frame: CGRect(x: 0, y: 0, width: cardSize.width, height: cardSize.height * count))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        if let pi = NSPrintOperation.current?.printInfo {
            pi.leftMargin = 0
            pi.rightMargin = 0
            pi.topMargin = 0
            pi.bottomMargin = 0
            pi.isHorizontallyCentered = false
            pi.isVerticallyCentered = false
            pi.scalingFactor = 1.0
        }
        range.pointee = NSRange(location: 1, length: max(1, doc.pageCount))
        return true
    }

    override func locationOfPrintRect(_ rect: NSRect) -> NSPoint {
        let paperH = NSPrintOperation.current?.printInfo.paperSize.height ?? cardSize.height
        return NSPoint(x: 0, y: max(0, paperH - rect.height))
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(page - 1) * cardSize.height, width: cardSize.width, height: cardSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        for i in 0..<doc.pageCount {
            let pageRect = rectForPage(i + 1)
            guard pageRect.intersects(dirtyRect), let page = doc.page(at: i) else { continue }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: pageRect.minY)
            page.draw(with: .mediaBox, to: ctx)
            ctx.restoreGState()
        }
    }
}

/// Printing and PDF output.
///
/// SwiftUI's Canvas does not draw through NSView's print path (pages come out blank),
/// so we first render a vector PDF with ImageRenderer (one 100×148mm page per card)
/// and then print that PDF via PostcardPrintView (so hardware unprintable margins
/// never shift the physical coordinates) or save it directly.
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

    static func configureHagakiPrintInfo(_ info: NSPrintInfo) {
        let targetW = Postcard.sizePt.width
        let targetH = Postcard.sizePt.height
        info.paperSize = Postcard.sizePt
        info.orientation = .portrait
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.scalingFactor = 1.0

        guard !info.printer.name.isEmpty else { return }
        let pmSession: PMPrintSession = OpaquePointer(info.pmPrintSession())
        var currentPrinter: PMPrinter?
        guard PMSessionGetCurrentPrinter(pmSession, &currentPrinter) == noErr,
              let printer = currentPrinter else { return }
        var paperListCF: Unmanaged<CFArray>?
        guard PMPrinterGetPaperList(printer, &paperListCF) == noErr,
              let cfArray = paperListCF?.takeUnretainedValue() else { return }

        let count = CFArrayGetCount(cfArray)
        var bestPaper: PMPaper?
        var bestIsBordered = false
        for i in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(cfArray, i) else { continue }
            let paper: PMPaper = OpaquePointer(raw)
            var w: Double = 0, h: Double = 0
            guard PMPaperGetWidth(paper, &w) == noErr,
                  PMPaperGetHeight(paper, &h) == noErr else { continue }
            guard abs(w - targetW) < 4.0 && abs(h - targetH) < 4.0 else { continue }

            var margins = PMPaperMargins()
            let hasMargins = PMPaperGetMargins(paper, &margins) == noErr
            let isBordered = hasMargins && (margins.left > 0.5 || margins.top > 0.5)
            var idCF: Unmanaged<CFString>?
            let paperID = (PMPaperGetID(paper, &idCF) == noErr ? (idCF?.takeUnretainedValue() as String?) : nil)?.lowercased() ?? ""
            let looksBorderless = paperID.contains("borderless") || paperID.contains("fullbleed") || !isBordered
            let prefer = !looksBorderless
            if bestPaper == nil || (prefer && !bestIsBordered) {
                bestPaper = paper
                bestIsBordered = prefer
            }
        }

        if let chosen = bestPaper {
            var newFormat: PMPageFormat?
            if PMCreatePageFormatWithPMPaper(&newFormat, chosen) == noErr, let newFormat {
                let destFormat: PMPageFormat = OpaquePointer(info.pmPageFormat())
                if PMCopyPageFormat(newFormat, destFormat) == noErr {
                    info.updateFromPMPageFormat()
                    info.orientation = .portrait
                    info.topMargin = 0
                    info.bottomMargin = 0
                    info.leftMargin = 0
                    info.rightMargin = 0
                    info.isHorizontallyCentered = false
                    info.isVerticallyCentered = false
                    info.scalingFactor = 1.0
                }
            }
        }
    }

    static func makeHagakiPrintInfo() -> NSPrintInfo {
        let info = NSPrintInfo(dictionary: [:])
        if info.printer.name.isEmpty && !NSPrintInfo.shared.printer.name.isEmpty {
            info.printer = NSPrintInfo.shared.printer
        }
        configureHagakiPrintInfo(info)
        let pf: PMPageFormat = OpaquePointer(info.pmPageFormat())
        if PMSetScale(pf, 100.0) == noErr {
            info.updateFromPMPageFormat()
        }
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.scalingFactor = 1.0
        let ps: PMPrintSettings = OpaquePointer(info.pmPrintSettings())
        if PMSetDuplex(ps, PMDuplexMode(kPMDuplexNone)) == noErr {
            info.updateFromPMPrintSettings()
        }
        return info
    }

    @MainActor
    static func print(_ cards: [Recipient], senderFor: (Recipient) -> Sender, settings: PrintSettings) {
        guard !cards.isEmpty,
              let doc = PDFDocument(data: makePDF(cards, senderFor: senderFor, settings: settings)) else { return }
        let info = makeHagakiPrintInfo()
        let view = PostcardPrintView(doc: doc, cardSize: Postcard.sizePt)
        let op = NSPrintOperation(view: view, printInfo: info)
        op.jobTitle = "宛名印刷 (\(cards.count)枚)"
        op.printPanel.options.insert(.showsPageRange)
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
