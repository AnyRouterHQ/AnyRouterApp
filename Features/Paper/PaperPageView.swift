import MarkdownUI
import SwiftUI

struct PaperPageView: View {
    let markdown: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17

    var body: some View {
        Markdown(PaperMathLogic.renderable(markdown))
            .markdownTheme(.anyRouter(size: size))
            .markdownImageProvider(PaperFormulaProvider(size: size))
            .markdownInlineImageProvider(PaperInlineFormulaProvider(size: size))
            .markdownBlockStyle(\.tableCell) { configuration in
                // One element a cell, not selectable: a one-letter cell is too small a target to select (verify-ui
                // 47245666224), and the Markdown view holds the text to copy.
                configuration.label
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                    .textSelection(.disabled)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A formula on its own line, centred and never wider than the page. Any other image is not loaded, as in a chat reply.
struct PaperFormulaProvider: ImageProvider {
    let size: CGFloat

    @ViewBuilder
    func makeImage(url: URL?) -> some View {
        if let formula = PaperMathLogic.formula(from: url) {
            let image = PaperMathImage.render(formula.latex, display: formula.isBlock, size: size)
                ?? PaperMathImage.source(formula.latex, size: size)
            Image(uiImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                .frame(maxWidth: .infinity)
        } else {
            BlockedImageProvider().makeImage(url: url)
        }
    }
}

struct PaperInlineFormulaProvider: InlineImageProvider {
    let size: CGFloat

    func image(with url: URL, label: String) async throws -> Image {
        guard let formula = PaperMathLogic.formula(from: url) else { throw BlockedInlineImageProvider.Blocked() }
        guard let image = PaperMathImage.render(formula.latex, display: formula.isBlock, size: size) else {
            return Image(uiImage: PaperMathImage.source(formula.latex, size: size)).renderingMode(.template)
        }
        let descent = await PaperMathImage.descent(formula.latex, size: size)
        return Image(uiImage: image.withBaselineOffset(fromBottom: descent)).renderingMode(.template)
    }
}
