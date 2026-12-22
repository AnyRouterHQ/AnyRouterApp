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
        case .chart, .figures, .draft, .timeline: MarkdownReply(text: card.text)
        }
    }

    private var pasted: String {
        if case .table(let cells) = card.content { cells.pasted } else { card.text }
    }
}
