import SwiftUI

/// One chat in every list of chats: the model's logo, the title, then the date and the start of the newest message.
/// The leading mark says who answers in the chat, so an agent's chat shows the agent's icon there.
struct ThreadRow: View {
    let thread: ThreadRecord
    let now: Date
    let summaries: ThreadSummaries
    /// The section header already names the day.
    var dayIsInHeader = false
    /// The text a search matched, shown in place of the newest message.
    var snippet: String?
    var showsPin = false

    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil in previews.
    @Environment(AppState.self) private var app: AppState?
    @Environment(\.waitingChats) private var waitingChats

    private var date: String { ThreadListLogic.dateLabel(thread.updatedAt, now: now, dayIsInHeader: dayIsInHeader) }

    func spokenDetails(agent: AgentBadge?, needsYou: Bool) -> String {
        let summary = summaries.summary(of: thread)
        return ThreadRowLogic.spokenDetails(
            date: date, isPinned: thread.isPinned, needsYou: needsYou, agent: ThreadRowLogic.botLabel(agent, title: thread.title),
            preview: snippet ?? summary.preview, modelName: summary.modelName)
    }

    var body: some View {
        let summary = summaries.summary(of: thread)
        let agent = app?.agents.badge(for: thread)
        let needsYou = waitingChats.contains(thread.id)
        HStack(spacing: 12) {
            // At accessibility sizes the text needs the whole width.
            if !typeSize.isAccessibilitySize {
                Group {
                    if let agent {
                        AgentIcon(agent.icon, id: thread.agentID, size: 28)
                    } else {
                        ModelLogo(brand: summary.modelID.map { ModelBrand.resolve(id: $0) } ?? .unknown, size: markSize)
                    }
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.headline)
                    // One line at the default size; above it the title wraps instead of being cut (accessibility audit).
                    .lineLimit(typeSize > .large ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    // The title is the row's one element: VoiceOver reads the rest as its value.
                    .accessibilityValue(spokenDetails(agent: agent, needsYou: needsYou))
                details(preview: ThreadRowLogic.line(
                    needsYou: needsYou, bot: ThreadRowLogic.botLabel(agent, title: thread.title), text: snippet ?? summary.preview))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if showsPin && thread.isPinned {
                Spacer(minLength: 0)
                Image(systemName: "pin.fill").foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private func details(preview: String?) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(date).lineLimit(1).fixedSize()
            // A search match can sit past the first line.
            if let preview { Text(preview).lineLimit(typeSize.isAccessibilitySize ? 3 : snippet == nil ? 1 : 2) }
        }
    }
}

/// A chat row that opens its chat.
struct ThreadRowButton: View {
    let row: ThreadRow
    let action: () -> Void
    @Environment(AppState.self) private var app: AppState?
    @Environment(\.waitingChats) private var waitingChats

    var body: some View {
        Button(action: action) { row }
            .foregroundStyle(.primary)
            .accessibilityValue(row.spokenDetails(
                agent: app?.agents.badge(for: row.thread), needsYou: waitingChats.contains(row.thread.id)))
    }
}

/// Pinned chats, then the rest by date, as sections of a `List`.
struct ThreadSections: View {
    let sections: ThreadListLogic.Sections
    let now: Date
    let summaries: ThreadSummaries
    @Binding var editing: ThreadEditing
    let onOpen: (UUID) -> Void

    var body: some View {
        if !sections.pinned.isEmpty {
            Section("Pinned") { rows(sections.pinned, dayIsInHeader: false) }
        }
        ForEach(ThreadListLogic.dateGroups(of: sections.recent, now: now)) { group in
            Section(group.title) { rows(group.threads, dayIsInHeader: true) }
        }
    }

    private func rows(_ threads: [ThreadRecord], dayIsInHeader: Bool) -> some View {
        ForEach(threads) { thread in
            ThreadRowButton(row: ThreadRow(thread: thread, now: now, summaries: summaries, dayIsInHeader: dayIsInHeader)) {
                onOpen(thread.id)
            }
            // The iPad sidebar highlights the open chat.
            .tag(SidebarItem.chat(thread.id))
            .threadActions(thread, editing: $editing)
        }
    }
}
