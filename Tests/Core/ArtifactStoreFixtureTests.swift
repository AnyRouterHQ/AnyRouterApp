import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The chat store as the build before artifacts saved it: `ThreadRecord` and `MessageRecord` with every stored field they
/// had, and no `ArtifactRecord`. Nested like a `VersionedSchema`, so the entity names stay `ThreadRecord` and `MessageRecord`.
enum PreArtifactSchema {
    @Model
    final class ThreadRecord {
        @Attribute(.unique) var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var isPinned: Bool
        var isArchived: Bool = false
        var modelID: String?
        var thinkingEnabled: Bool = false
        var toolsDisabled: Bool = false
        var instructions: String?
        var compactionData: Data?
        var queueData: Data?
        var titleSourceRaw: String?
        var profileSnapshotData: Data?
        var memoryOff: Bool = false
        var notesData: Data?
        var toolSnapshot: [String] = []
        var toolPick: [String] = []
        var toolPickCompactions = 0
        @Relationship(deleteRule: .cascade, inverse: \PreArtifactSchema.MessageRecord.thread)
        var messages: [PreArtifactSchema.MessageRecord] = []

        init(id: UUID, title: String, date: Date) {
            self.id = id
            self.title = title
            self.createdAt = date
            self.updatedAt = date
            self.isPinned = false
        }
    }

    @Model
    final class MessageRecord {
        @Attribute(.unique) var id: UUID
        var roleRaw: String
        var content: String
        var createdAt: Date
        var thread: PreArtifactSchema.ThreadRecord?
        var toolTraceData: Data?
        var reasoningData: Data?
        var metadataData: Data?
        var modelName: String?
        var modelID: String?
        var attachmentsData: Data?
        var origin: String?
        var failureData: Data?
        var memoryUpdatesData: Data?
        var memoryHitsData: Data?
        var skillProposalsData: Data?
        var injectedContext: String? = nil
        var sentRoundsData: Data? = nil

        init(id: UUID, role: String, content: String, date: Date) {
            self.id = id
            self.roleRaw = role
            self.content = content
            self.createdAt = date
        }
    }
}

/// A phone that updates keeps its chats: a store saved before `ArtifactRecord` and `MessageRecord.artifacts` existed opens
/// with the app's schema, and its replies can take artifacts. A store that fails to open costs the user their history.
@MainActor
struct ArtifactStoreFixtureTests {
    @Test func aStoreSavedBeforeArtifactsOpensWithItsChats() throws {
        let url = makeTempDirectory().appending(path: "default.store")
        let threadID = UUID(), replyID = UUID()
        let date = Date(timeIntervalSince1970: 1_000)
        do {
            let old = try ModelContainer(
                for: PreArtifactSchema.ThreadRecord.self, PreArtifactSchema.MessageRecord.self,
                configurations: ModelConfiguration(url: url))
            let context = ModelContext(old)
            let thread = PreArtifactSchema.ThreadRecord(id: threadID, title: "Old chat", date: date)
            context.insert(thread)
            let reply = PreArtifactSchema.MessageRecord(id: replyID, role: "assistant", content: "Old answer", date: date)
            context.insert(reply)
            reply.thread = thread
            try context.save()
        }

        let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
        let replies = try context.fetch(FetchDescriptor<MessageRecord>())
        #expect(replies.map(\.id) == [replyID])
        let reply = try #require(replies.first)
        #expect(reply.content == "Old answer" && reply.thread?.id == threadID && reply.thread?.title == "Old chat")
        #expect(reply.artifacts.isEmpty)

        let artifact = ArtifactRecord(title: "Chart", entryPath: "index.html", filePaths: ["index.html"])
        context.insert(artifact)
        artifact.message = reply
        try context.save()
        #expect(reply.artifacts.map(\.localID) == [artifact.localID])
    }
}
