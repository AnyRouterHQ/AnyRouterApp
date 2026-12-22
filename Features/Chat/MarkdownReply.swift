import MarkdownUI
import SwiftUI

struct MarkdownReply: View {
    let text: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let signpost = Perf.signposter.beginInterval("markdown.split")
        let blocks = RichBlocks.split(text)
        Perf.signposter.endInterval("markdown.split", signpost)
        let points = ReplyText.points(size, step: settings.replyTextStep)
        let base = ReplyText.points(17, step: settings.replyTextStep)
        let font = settings.replyFont
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                Group {
                    if RichBlocks.isCard(block) {
                        RichBlock(text: block, index: index).equatable()
                    } else if MarkdownBlocks.isSelectableText(block) {
                        SelectableReplyBlock(text: block, size: base, scaledSize: points, font: font).equatable()
                    } else {
                        MarkdownBlock(text: block, size: points, font: font).equatable()
                    }
                }
                .padding(.top, index == 0 ? 0 : points * MarkdownBlocks.gap(before: block, after: blocks[index - 1]))
            }
        }
    }
}

private struct MarkdownBlock: View, Equatable {
    let text: String
    let size: CGFloat
    let font: ReplyFont

    var body: some View {
        Markdown(MarkdownEmphasis.repair(text))
            .markdownTheme(.anyRouter(size: size, font: font))
            .markdownImageProvider(BlockedImageProvider())
            .markdownInlineImageProvider(BlockedInlineImageProvider())
            .textSelection(.enabled)
    }
}
