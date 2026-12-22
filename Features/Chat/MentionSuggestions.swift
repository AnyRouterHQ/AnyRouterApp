import SwiftUI

struct MentionSuggestions: View {
    let items: [MentionItem]
    let glassNamespace: Namespace.ID
    let prompt: String
    let emptyText: String
    var onClose: (() -> Void)?
    let onPick: (MentionItem) -> Void

    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44
    private let visibleRows = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(prompt).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if let onClose {
                    Button(role: .close, action: onClose)
                        .accessibilityIdentifier("mention.close")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            if items.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                    .padding(.horizontal, 16)
            } else {
                List(items) { item in
                    Button { onPick(item) } label: {
                        HStack {
                            Label { Text(item.title) } icon: { MentionIcon(item: item) }
                            Spacer()
                            Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: rowHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.isAvailable)
                    .accessibilityIdentifier("mention.\(item.id)")
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, rowHeight)
                .frame(height: rowHeight * CGFloat(min(items.count, visibleRows)))
            }
        }
        // A floating panel over the chat, so it takes glass directly, like the composer field.
        .glassEffect(.regular, in: .rect(cornerRadius: ARTheme.radiusXL))
        .glassEffectID("mention", in: glassNamespace)
        .accessibilityIdentifier("mention.panel")
    }
}

private struct MentionIcon: View {
    let item: MentionItem

    var body: some View {
        if case .bot(let id, let face) = item.kind { AgentIcon(face, id: id) } else { ToolSourceIcon(icon: item.icon) }
    }
}

struct MentionChips: View {
    let mentions: [MentionItem]
    let onRemove: (MentionItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(mentions) { item in
                    Button { onRemove(item) } label: {
                        HStack(spacing: 6) {
                            Label { Text(item.title) } icon: { MentionIcon(item: item) }
                            Image(systemName: "xmark").font(.caption)
                        }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Remove \(item.title)")
                    .accessibilityIdentifier("mention.chip.\(item.id)")
                }
            }
        }
    }
}
