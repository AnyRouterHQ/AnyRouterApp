import SwiftData
import SwiftUI

struct ArchivedChatsScreen: View {
    @Environment(ShellModel.self) private var shell
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]
    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()

    var body: some View {
        let archived = ThreadListLogic.archived(from: threads)
        List(archived) { thread in
            ThreadRowButton(row: ThreadRow(thread: thread, now: .now, summaries: summaries)) {
                shell.openFromSearch(threadID: thread.id)
            }
            .threadActions(thread, editing: $editing)
        }
        .listStyle(.plain)
        .navigationTitle("Archived chats")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if archived.isEmpty {
                ContentUnavailableView("No archived chats", systemImage: "archivebox")
            }
        }
        .threadEditingDialogs($editing)
    }
}
