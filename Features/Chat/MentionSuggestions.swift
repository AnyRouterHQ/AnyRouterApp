import Accessibility
import SwiftUI

/// The list over the field: what "@" can mention, and the "/" commands.
struct MentionSuggestions: View {
    let items: [MentionItem]
    let glassNamespace: Namespace.ID
    /// Nil shows no line above the rows.
    var prompt: String?
    var emptyText = ""
    var visibleRows = 5
    /// Said by VoiceOver when the list opens and each time these words change: the focus stays in the field.
    var announcement: String?
    var onClose: (() -> Void)?
    let onPick: (MentionItem) -> Void

    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Tall rows leave room for the chat over the keyboard; the list scrolls.
    private var rowsOnScreen: Int { min(items.count, typeSize.isAccessibilitySize ? 3 : visibleRows) }

    var body: some View {
        VStack(spacing: 0) {
            if let prompt {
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
            }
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
                    // The row has its height already. The list's own padding made it 74 pt, so 3 of the 6 commands were on
                    // screen (verify-ui 51243019792).
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, rowHeight)
                .frame(height: rowHeight * CGFloat(rowsOnScreen))
            }
        }
        // A floating panel over the chat, so it takes glass directly, like the composer field.
        .glassEffect(.regular, in: .rect(cornerRadius: ARTheme.radiusXL))
        .glassEffectID("mention", in: glassNamespace)
        .accessibilityIdentifier("mention.panel")
        .onChange(of: announcement, initial: true) { announce() }
    }

    /// High, so the echo of the typed character does not cut it off.
    private func announce() {
        guard let announcement else { return }
        var words = AttributedString(announcement)
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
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
