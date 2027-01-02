import SwiftData
import SwiftUI

/// What the search field of the channels panel finds, as sections of its list: chats, tasks, files and bots.
struct ChannelSearchResults: View {
    struct OpenFile: Identifiable {
        let item: ArtifactListItem
        let record: ArtifactRecord?
        var id: ArtifactListItem.ID { item.id }
    }

    let query: String
    let threads: [ThreadRecord]
    let now: Date
    let summaries: ThreadSummaries
    @Binding var editing: ThreadEditing
    @Binding var file: OpenFile?
    @Binding var failure: String?

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Query(sort: \ArtifactRecord.updatedAt, order: .reverse) private var records: [ArtifactRecord]

    var body: some View {
        let hits = ThreadSearchLogic.results(in: threads, query: query)
        let files = ArtifactListLogic.items(local: records, remote: [])
        let found = ChannelSearchLogic.results(
            query: query, chats: hits, tasks: app.agents.taskItems, artifacts: files, bots: app.agents.agents)
        if found.isEmpty {
            ContentUnavailableView.search(text: query).listRowSeparator(.hidden)
        }
        if !found.chats.isEmpty {
            Section("Chats") { ThreadSearchResults(results: hits, now: now, summaries: summaries, editing: $editing) }
        }
        if !found.tasks.isEmpty {
            Section("Tasks") {
                ForEach(app.agents.taskItems.filter { found.tasks.contains($0.id) }) { item in
                    Button { open(item) } label: {
                        VStack(alignment: .leading) {
                            Text(item.title)
                            Text(AgentTaskLogic.line(item)).font(.subheadline).foregroundStyle(ARPalette.quiet)
                        }
                    }
                    .accessibilityIdentifier("search.task.\(item.id)")
                }
            }
        }
        if !found.artifacts.isEmpty {
            Section("Files") {
                ForEach(files.filter { found.artifacts.contains($0.id) }) { item in
                    Button { file = OpenFile(item: item, record: records.first { $0.localID == item.localID }) } label: {
                        Label(item.title, systemImage: ArtifactListLogic.symbol(item.kind))
                    }
                    .accessibilityIdentifier("search.artifact.\(item.id)")
                }
            }
        }
        if !found.bots.isEmpty {
            Section("Bots") {
                ForEach(app.agents.agents.filter { found.bots.contains($0.id) }) { bot in
                    Button { shell.openChat(of: bot.id, in: app, failure: $failure) } label: {
                        Label { Text(bot.name) } icon: { AgentFace(agent: bot, size: 28, isStill: true).accessibilityHidden(true) }
                    }
                    .accessibilityIdentifier("search.bot.\(bot.id)")
                }
            }
        }
    }

    /// A run of a bot's own chat has no page.
    private func open(_ item: AgentTaskItem) {
        switch item.target {
        case .task(let id): shell.openTask(id)
        case .chat(let agentID): shell.openChat(of: agentID, in: app, failure: $failure)
        }
    }
}
