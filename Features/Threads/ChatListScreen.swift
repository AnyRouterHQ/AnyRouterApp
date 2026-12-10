import SwiftData
import SwiftUI

/// The root of the Chats tab: pinned and recent chats as a plain list, like Messages. Tapping a row opens the chat.
struct ChatListScreen: View {
    @Environment(ShellModel.self) private var shell
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()

    var body: some View {
        let sections = ThreadListLogic.sections(from: threads, recentLimit: nil)
        List {
            if !sections.pinned.isEmpty {
                Section("Pinned") { rows(sections.pinned) }
            }
            if !sections.recent.isEmpty {
                Section("Recents") { rows(sections.recent) }
            }
        }
        .overlay {
            if sections.isEmpty { ContentUnavailableView("No chats yet", systemImage: "bubble.left") }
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
    }

    private func rows(_ items: [ThreadRecord]) -> some View {
        ForEach(items) { thread in
            Button { shell.select(threadID: thread.id, closeSidebar: false) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(thread.title).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(ThreadListLogic.dateLabel(thread.updatedAt, now: .now))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .threadActions(thread, editing: $editing)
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
