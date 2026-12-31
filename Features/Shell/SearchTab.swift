import SwiftData
import SwiftUI

/// The Search tab of the compact root: one field over chats, tasks, artifacts and bots.
struct SearchTab: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.modelContext) private var context
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]
    @Query(sort: \ArtifactRecord.updatedAt, order: .reverse) private var records: [ArtifactRecord]

    @State private var query = ""
    @State private var summaries = ThreadSummaries()
    @State private var failures: String?

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let hits = isSearching ? ThreadSearchLogic.results(in: threads, query: query) : []
        let artifacts = isSearching ? ArtifactListLogic.items(local: records, remote: []) : []
        let results = SearchTabLogic.results(
            query: query, chats: hits, tasks: app.agents.taskItems, artifacts: artifacts, bots: app.agents.agents)
        List {
            if isSearching, !results.chats.isEmpty {
                Section("Chats") {
                    ForEach(hits) { hit in
                        Button { shell.openFromSearch(threadID: hit.thread.id) } label: {
                            ThreadRow(thread: hit.thread, now: .now, summaries: summaries, snippet: hit.snippet)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.chat.\(hit.thread.id)")
                    }
                }
            }
            if isSearching, !results.tasks.isEmpty {
                Section("Tasks") {
                    ForEach(app.agents.taskItems.filter { results.tasks.contains($0.id) }) { item in
                        Button { shell.openTask(item.id) } label: {
                            VStack(alignment: .leading) {
                                Text(item.title)
                                Text(AgentTaskLogic.line(item)).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("search.task.\(item.id)")
                    }
                }
            }
            if isSearching, !results.artifacts.isEmpty {
                Section("Make") {
                    ForEach(artifacts.filter { results.artifacts.contains($0.id) }) { item in
                        Button { shell.open(.artifacts) } label: {
                            Label(item.title, systemImage: ArtifactListLogic.symbol(item.kind))
                        }
                        .accessibilityIdentifier("search.artifact.\(item.id)")
                    }
                }
            }
            if isSearching, !results.bots.isEmpty {
                Section("Bots") {
                    ForEach(app.agents.agents.filter { results.bots.contains($0.id) }) { bot in
                        Button { shell.openChat(of: bot.id, in: app, failure: $failures) } label: {
                            Label(bot.name, systemImage: ShellSymbol.bots)
                        }
                        .accessibilityIdentifier("search.bot.\(bot.id)")
                    }
                }
            }
        }
        .listStyle(.plain)
        .readableList()
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query, isPresented: Bindable(shell).isSearchPresented,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search chats, tasks, artifacts and bots")
        .onChange(of: shell.isSearchPresented) { _, presented in if !presented { query = "" } }
        .overlay {
            if isSearching, results.isEmpty { ContentUnavailableView.search(text: query) }
            else if !isSearching {
                ContentUnavailableView {
                    Label("Search", systemImage: ShellSymbol.search)
                } description: {
                    Text("Find a chat, task, artifact or bot.")
                }
            }
        }
        .failureAlert($failures)
        .accessibilityIdentifier("search.list")
    }
}
