import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// A read page as a PDF to share: the Page view drawn on white, one page as tall as its text. It is drawn when the
/// share sheet asks for it.
struct PaperPDF: Transferable {
    let markdown: String
    let title: String

    static let width: CGFloat = 612
    static let margin: CGFloat = 48

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { page in try await page.data() }
            .suggestedFileName { $0.title + ".pdf" }
    }

    @MainActor
    func data() throws -> Data {
        let page = PaperPageView(markdown: markdown)
            .frame(width: Self.width - 2 * Self.margin, alignment: .leading)
            .padding(Self.margin)
            .background(.white)
            .environment(\.colorScheme, .light)
        let data = NSMutableData()
        ImageRenderer(content: page).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
        }
        guard data.length > 0 else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}
