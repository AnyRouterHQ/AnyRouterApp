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
        delete(thread, withRunsIn: context)
    }

    /// Removes every thread; messages go with them (cascade). Every artifact on the device goes too; published ones still
    /// exist on AnyRouter. The saved preview pages of private artifacts go too, and so do the files the chats wrote, which
    /// nothing else deletes. The files of a bot stay with the bot, like its memory. A channel stays too, with what its messages
    /// asked for gone.
    ///
    /// One record at a time: after a batch delete, the records that a reply still holds do not say that they are gone
    /// (`ChatViewModel.isGone`), and the next word of that reply would be written to one.
    static func deleteAll(in context: ModelContext, files: AttachmentStore = .shared, artifacts: ArtifactFiles = .shared,
                          previews: ArtifactPreviewCache = .shared, drafts: ChatDraftStore = .shared,
                          chats: OpenChatsStore = .shared, folders: WorkspaceFolders = .shared) {
        chats.deleteAll()
        drafts.removeAll()
        files.deleteAll()
        artifacts.deleteAll()
        previews.removeAll()
        folders.deleteChats()
        for artifact in (try? context.fetch(FetchDescriptor<ArtifactRecord>())) ?? [] { context.delete(artifact) }
        for thread in (try? context.fetch(FetchDescriptor<ThreadRecord>())) ?? [] { delete(thread, withRunsIn: context) }
        for request in (try? context.fetch(FetchDescriptor<ChannelRequestRecord>())) ?? [] { context.delete(request) }
        for task in (try? context.fetch(FetchDescriptor<ChannelTaskRecord>())) ?? [] { context.delete(task) }
        for task in (try? context.fetch(FetchDescriptor<AgentTaskRecord>())) ?? [] { context.delete(task) }
    }

    /// A reply that waits for an answer has a run that is kept apart from its chat. Left behind, it would wait forever.
    private static func delete(_ thread: ThreadRecord, withRunsIn context: ModelContext) {
        // A bot writes with a view model of its own, which is not among the open chats.
        for reply in thread.messages where LiveReplies.shared.ids.contains(reply.id) { LiveReplies.shared.stop(reply.id) }
        let id = thread.id
        let runs = try? context.fetch(FetchDescriptor(predicate: #Predicate<AgentRunRecord> { $0.threadID == id }))
        for run in runs ?? [] { context.delete(run) }
        // The cascade may wait for the next save, and until then a reply does not say that it is gone.
        for message in thread.messages { context.delete(message) }
        context.delete(thread)
    }
}
