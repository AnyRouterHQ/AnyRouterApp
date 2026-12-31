import SwiftData
import SwiftUI

/// The root of the Chats tab: a search field, pinned chats, then the rest by date. Tapping a row opens the chat.
struct ChatListScreen: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()
    /// Read again when the app comes back, so a list left open overnight does not still say "Today".
    @State private var now = Date.now
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let results = isSearching ? ThreadSearchLogic.results(in: threads, query: query) : []
        let sections = ThreadListLogic.sections(from: threads, includesBots: !AgentsEntry.isShown)
        List {
            if isSearching {
                ThreadSearchResults(results: results, now: now, summaries: summaries, editing: $editing)
            } else {
                archivedRow
                ThreadSections(sections: sections, now: now, summaries: summaries, editing: $editing) { id in
                    shell.openFromSearch(threadID: id)
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("chats.list")
        .overlay {
            if isSearching {
                if results.isEmpty { ContentUnavailableView.search(text: query) }
            } else if sections.isEmpty {
                emptyState
            }
        }
        .navigationTitle("Chats")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query, isPresented: Bindable(shell).isSearchPresented,
            placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { shell.isMenuPresented = true } label: { Label("Menu", systemImage: "line.3.horizontal") }
                    .accessibilityIdentifier("topbar.menu")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { shell.newChat() } label: { Label("New chat", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("sidebar.compose")
            }
            ToolbarItem(placement: .topBarTrailing) { AccountAvatarButton() }
        }
        .threadEditingDialogs($editing)
        .onAppear { now = .now }
        .onChange(of: shell.isSearchPresented) { _, presented in if !presented { query = "" } }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
    }

    /// First, not after the last chat: in a long list nobody would find it there.
    @ViewBuilder private var archivedRow: some View {
        let count = ThreadListLogic.archived(from: threads).count
        if count > 0 {
            NavigationLink(value: ChatRoute.archived) {
                Label("Archived chats", systemImage: "archivebox").badge(count)
            }
            .accessibilityIdentifier("chats.archived")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No chats yet", systemImage: "bubble.left")
        } description: {
            Text("Your chats show up here.")
        } actions: {
            Button { shell.newChat() } label: { Text("New chat").prominentLabel() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("chats.empty.new")
        }
    }
}

#Preview("Chats") {
    let container = try! ModelContainer.anyRouter(inMemory: true)
    for (i, title) in ["Trip to Lisbon", "Swift concurrency", "Recipe ideas"].enumerated() {
        container.mainContext.insert(ThreadRecord(title: title, isPinned: i == 0))
    }
    return NavigationStack { ChatListScreen() }
        .environment(ShellModel())
        .modelContainer(container)
}
