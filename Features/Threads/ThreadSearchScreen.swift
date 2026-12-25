import SwiftData
import SwiftUI

private enum SearchRoute: Hashable { case archived }

/// The search of an iPad window, as a sheet. The iPhone searches in the chat list (`ChatListScreen`).
struct ThreadSearchScreen: View {
    @Environment(ShellModel.self) private var shell
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var query = ""
    /// True from the first frame, so the keyboard is up as soon as the screen is.
    @State private var isSearching = false
    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()

    private var archived: [ThreadRecord] { ThreadListLogic.archived(from: threads) }
    private var isBlank: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let results = ThreadSearchLogic.results(in: threads, query: query)
        let all = ThreadListLogic.sections(from: threads, recentLimit: nil, includesBots: !AgentsEntry.isShown)
        NavigationStack {
            List {
                if isBlank {
                    ThreadSections(
                        sections: all, now: .now, summaries: summaries, editing: $editing
                    ) { shell.openFromSearch(threadID: $0) }
                    if !archived.isEmpty {
                        Section {
                            NavigationLink(value: SearchRoute.archived) {
                                Label("Archived chats", systemImage: "archivebox").badge(archived.count)
                            }
                            .accessibilityIdentifier("chats.archived")
                        }
                    }
                } else {
                    ThreadSearchResults(results: results, now: .now, summaries: summaries, editing: $editing)
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("search.list")
            .scrollDismissesKeyboard(.immediately)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { shell.isSearchPresented = false }
                }
            }
            .overlay {
                if isBlank {
                    if all.isEmpty && archived.isEmpty { ContentUnavailableView("No chats yet", systemImage: "bubble.left") }
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .threadEditingDialogs($editing)
            .navigationDestination(for: SearchRoute.self) { _ in ArchivedChatsScreen() }
        }
        .onAppear { isSearching = true }
    }
}

/// The chats a typed search found, each with the text that matched.
struct ThreadSearchResults: View {
    let results: [ThreadSearchLogic.Hit]
    let now: Date
    let summaries: ThreadSummaries
    @Binding var editing: ThreadEditing
    @Environment(ShellModel.self) private var shell

    var body: some View {
        ForEach(results) { hit in
            ThreadRowButton(row: ThreadRow(
                thread: hit.thread, now: now, summaries: summaries, snippet: hit.snippet, showsPin: true)) {
                shell.openFromSearch(threadID: hit.thread.id)
            }
            .threadActions(hit.thread, editing: $editing)
        }
    }
}

#Preview("Search") {
    let container = try! ModelContainer.anyRouter(inMemory: true)
    for (i, title) in ["Trip to Lisbon", "Swift concurrency", "Recipe ideas"].enumerated() {
        container.mainContext.insert(ThreadRecord(title: title, isPinned: i == 0))
    }
    return ThreadSearchScreen()
        .environment(ShellModel())
        .modelContainer(container)
}
