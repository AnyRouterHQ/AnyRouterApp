import SwiftUI

/// The reply a card is in. Without one (a preview, a page of an artifact) a card only shows.
struct RichReplyContext: Equatable {
    var messageID: UUID?
    var date: Date?
    /// The reply is still being written.
    var isLive = false
    /// The reply is the last message and no other is on its way, so a choice can answer it.
    var canAnswer = false
    var steps: [ToolStep] = []
}

extension EnvironmentValues {
    @Entry var richReply = RichReplyContext()
    /// Sends a choice where no chat is on the screen: the page of a task. False when nothing was sent.
    @Entry var richAnswer: (@MainActor (String) async -> Bool)?
}

/// One block of a reply that holds a card (`RichBlocks.isCard`).
struct RichBlock: View, Equatable {
    let text: String
    let index: Int

    var body: some View { RichBlockReader(text: text, index: index) }
}

/// Reads the environment, which an `Equatable` view cannot hold.
private struct RichBlockReader: View {
    let text: String
    let index: Int
    @Environment(\.richReply) private var reply
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch RichBlocks.read(text, isLive: reply.isLive) {
        case .waiting:
            RichCardFrame(title: nil) { RichPlaceholderRow() }
        case .text(let text):
            asText(text)
        case .card(let card, let isWhole):
            let verdict = RichSource.check(card, against: reply.steps)
            let found = pages(of: card)
            if verdict == .wrong || found == nil {
                asText(card.text)
            } else {
                RichCardView(card: card, isWhole: isWhole, source: sourceLine(verdict), id: isWhole ? cardID : nil, articles: found ?? [])
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isWhole)
            }
        }
    }

    /// Nothing on a card can be tapped while it is written, or outside a chat.
    private var cardID: String? { reply.isLive ? nil : reply.messageID.map { "\($0.uuidString)#\(index)" } }

    /// Nil when a page of a digest is not one the reply found.
    private func pages(of card: RichCard) -> [ReplyFooter.Source]? {
        if case .digest(let picked) = card.content { RichSource.articles(picked, in: reply.steps) } else { [] }
    }

    private func sourceLine(_ verdict: RichSource.Verdict) -> String? {
        if case .proven(let step) = verdict { RichSource.line(for: step, at: reply.date) } else { nil }
    }

    /// The words of a card that cannot be drawn. A list of tasks in them has nowhere to keep its ticks.
    private func asText(_ text: String) -> some View {
        MarkdownReply(text: text).environment(\.richReply, RichReplyContext())
    }
}

/// What every card has around its content: a title, a line under it, and one line of source and time at the end.
struct RichCardFrame<Content: View>: View {
    let title: String?
    var subtitle: String?
    var footnote: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || subtitle != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let title { Text(title).font(.headline).accessibilityAddTraits(.isHeader) }
                    if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            content
            if let footnote { Text(footnote).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// A row that has not arrived, as tall as a row with one line.
struct RichPlaceholderRow: View {
    var body: some View {
        Text(verbatim: "Passport and tickets")
            .redacted(reason: .placeholder)
            .frame(maxWidth: .infinity, minHeight: ARTheme.controlSize, alignment: .leading)
            .accessibilityLabel("Loading")
    }
}

/// Rows with a line between them.
struct RichRows<Item, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Int, Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider() }
                row(index, item)
            }
        }
    }
}
