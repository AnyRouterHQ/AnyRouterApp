import SwiftUI
import UIKit

struct RichCardView: View {
    let card: RichCard
    /// `false`: more of the card is on its way.
    let isWhole: Bool
    /// Where the numbers are from, when that is proven.
    let source: String?
    /// Names the card for `RichStateStore`. Nil: nothing on it can be tapped.
    let id: String?
    /// The pages of a digest.
    var articles: [ReplyFooter.Source] = []

    var body: some View {
        content
            .contextMenu {
                if isWhole {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = pasted }
                    ShareLink(item: card.text)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reply.card.\(card.kind.rawValue)")
    }

    @ViewBuilder private var content: some View {
        switch card.content {
        case .checklist(let checks): RichChecklist(title: card.title, checks: checks, source: source, id: id)
        case .choice(let choice): RichChoice(title: card.title, choice: choice, source: source, id: id)
        case .table(let cells): RichTable(title: card.title, cells: cells, isWhole: isWhole, source: source)
        case .chart(let graph): RichChart(title: card.title, graph: graph, isWhole: isWhole, source: source)
        case .figures(let figures): RichFigures(title: card.title, figures: figures, source: source)
        case .draft(let text): RichDraft(title: card.title, text: text, isWhole: isWhole)
        case .timeline(let entries): RichTimeline(title: card.title, entries: entries, source: source)
        case .digest: RichDigest(title: card.title, articles: articles, isWhole: isWhole)
        }
    }

    private var pasted: String {
        switch card.content {
        case .table(let cells): cells.pasted
        case .chart(let graph): graph.cells.pasted
        default: card.text
        }
    }
}
