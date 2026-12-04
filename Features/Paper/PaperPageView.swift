import MarkdownUI
import SwiftUI

struct PaperPageView: View {
    let markdown: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17

    var body: some View {
        Markdown(PaperMathLogic.renderable(markdown))
            // Before the theme, or the theme replaces it. A cell is one element of at least 44 points and is not
            // selectable: the audit read a one-letter cell as a target too small to hit (verify-ui 47259616201).
            .markdownBlockStyle(\.tableCell) { configuration in
                configuration.label
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .textSelection(.disabled)
            }
            .markdownTheme(.anyRouter(size: size))
            .markdownImageProvider(PaperFormulaProvider(size: size))
            .markdownInlineImageProvider(PaperInlineFormulaProvider(size: size))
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
