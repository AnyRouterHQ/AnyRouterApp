import SwiftData
import SwiftUI

/// The root of the Chats tab: pinned chats, then the rest by date. Tapping a row opens the chat.
struct ChatListScreen: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()
    /// Read again when the app comes back, so a list left open overnight does not still say "Today".
    @State private var now = Date.now

    var body: some View {
        let sections = ThreadListLogic.sections(from: threads, recentLimit: nil)
        List {
            ThreadSections(sections: sections, now: now, summaries: summaries, editing: $editing) { id in
                shell.select(threadID: id, closeSidebar: false)
            }
        }
        .overlay {
            if sections.isEmpty { emptyState }
        }
        .navigationTitle("Chats")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { shell.presentSearch() } label: { Label("Search chats", systemImage: "magnifyingglass") }
                    .accessibilityIdentifier("sidebar.search")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { shell.newChat(closeSidebar: false) } label: { Label("New chat", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("sidebar.compose")
            }
        }
        .threadEditingDialogs($editing)
        .onAppear { now = .now }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No chats yet", systemImage: "bubble.left")
        } description: {
            // Every chat the query returns is archived when the sections are empty.
            Text(ThreadListLogic.emptyMessage(hasArchived: !threads.isEmpty))
        } actions: {
            Button { shell.newChat(closeSidebar: false) } label: { Text("New chat").prominentLabel() }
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
