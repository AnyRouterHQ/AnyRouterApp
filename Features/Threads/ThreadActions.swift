import Foundation
import SwiftData

@MainActor
enum ThreadActions {
    static func togglePin(_ thread: ThreadRecord) { thread.isPinned.toggle() }

    /// Archiving hides a chat from the sidebar and the search list without deleting it; pin and messages stay.
    static func toggleArchive(_ thread: ThreadRecord) { thread.isArchived.toggle() }

    /// An empty name keeps the old title. A new title is the user's: a generated one never replaces it.
    static func rename(_ thread: ThreadRecord, to proposed: String) {
        let title = ThreadListLogic.renamed(proposed)
        guard !title.isEmpty else { return }
        thread.title = title
        thread.titleSource = .user
    }

    /// The thread's draft and attachment files go with it, and so do its artifacts that were never published. A published one stays in
    /// the Artifacts list: its page still exists on AnyRouter.
    static func delete(_ thread: ThreadRecord, in context: ModelContext, files: AttachmentStore = .shared,
                       artifacts: ArtifactFiles = .shared, drafts: ChatDraftStore = .shared,
                       chats: OpenChatsStore = .shared) {
        chats.delete(thread.id)
        drafts.discard(thread.id, files: files)
        files.deleteThread(thread.id)
        for artifact in thread.messages.flatMap(\.artifacts) where artifact.remoteID == nil {
            artifacts.delete(artifact.localID)
            context.delete(artifact)
        }
        context.delete(thread)
    }

    /// Removes every thread; messages go with them (cascade). Every artifact on the device goes too; published ones still
    /// exist on AnyRouter. The saved preview pages of private artifacts go too.
    static func deleteAll(in context: ModelContext, files: AttachmentStore = .shared, artifacts: ArtifactFiles = .shared,
                          previews: ArtifactPreviewCache = .shared, drafts: ChatDraftStore = .shared,
                          chats: OpenChatsStore = .shared) {
        chats.deleteAll()
        drafts.removeAll()
        files.deleteAll()
        artifacts.deleteAll()
        previews.removeAll()
        try? context.delete(model: ArtifactRecord.self)
        try? context.delete(model: ThreadRecord.self)
    }
}
