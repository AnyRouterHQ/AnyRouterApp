import SwiftData
import SwiftUI

private enum SearchRoute: Hashable { case archived }

struct ThreadSearchScreen: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var query = ""
    /// True from the first frame, so the keyboard is up as soon as the screen is.
    @State private var isSearching = false
    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()
    /// Archived chats pushed over the list; ending the search on the way there must not close the screen.
    @State private var path: [SearchRoute] = []

    private var archived: [ThreadRecord] { ThreadListLogic.archived(from: threads) }
    private var isBlank: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let results = ThreadSearchLogic.results(in: threads, query: query)
        let all = ThreadListLogic.sections(from: threads, recentLimit: nil, includesBots: !AgentsEntry.isShown)
        NavigationStack(path: $path) {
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
                            .accessibilityIdentifier("search.archived")
                        }
                    }
                } else {
                    rows(results)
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
        // On iPhone, while the field is active the system shows its own × beside it in place of the toolbar, and that ×
        // only ended the search; the screen took a second tap (verify-ui 46208709025, PNGs before and after). There,
        // ending the search closes the screen (manager). Not in a regular-width sheet: on both iPads a scroll ended the
        // search and closed the screen, and Archived chats broke (verify-ui 46222433788).
        .onChange(of: isSearching) { _, active in
            if !active && path.isEmpty && sizeClass == .compact { shell.isSearchPresented = false }
        }
    }

    private func rows(_ results: [ThreadSearchLogic.Hit]) -> some View {
        ForEach(results) { hit in
            ThreadRowButton(row: ThreadRow(
                thread: hit.thread, now: .now, summaries: summaries, snippet: hit.snippet, showsPin: true)) {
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
