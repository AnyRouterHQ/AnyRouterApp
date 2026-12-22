import SwiftUI

/// Headlines with their site. Title, site and address are from the search results of the reply; the model only picks which.
struct RichDigest: View {
    static let rows = 3

    let title: String?
    let articles: [ReplyFooter.Source]
    let isWhole: Bool
    @State private var showsAll = false

    var body: some View {
        RichCardFrame(title: title) {
            if articles.isEmpty { RichPlaceholderRow() }
            RichRows(items: Array(articles.prefix(Self.rows))) { _, article in
                Link(destination: article.url) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(article.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        Text(article.host).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: ARTheme.controlSize, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens in Safari")
            }
            if isWhole, articles.count > Self.rows { RichShowAll(count: articles.count) { showsAll = true } }
        }
        .sheet(isPresented: $showsAll) { SourcesSheet(sources: articles) }
    }
}
