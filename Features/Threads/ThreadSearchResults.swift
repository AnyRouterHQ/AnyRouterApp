import SwiftUI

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
