import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The chat store as version 0.1.15 saved it, the last release before persistent agents: `ThreadRecord` without `agentID`
/// and none of the agent tables. The three records that relate to each other are copied here with every stored field; the
/// others have not changed since. Nested like a `VersionedSchema`, so the entity names stay the app's own.
enum PreAgentSchema {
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
        @Relationship(deleteRule: .cascade, inverse: \PreAgentSchema.MessageRecord.thread)
        var messages: [PreAgentSchema.MessageRecord] = []

        init(id: UUID, title: String, date: Date) {
            self.id = id
            self.title = title
            self.createdAt = date
            self.updatedAt = date
            self.isPinned = true
        }
    }

    @Model
    final class MessageRecord {
        @Attribute(.unique) var id: UUID
        var roleRaw: String
        var content: String
        var createdAt: Date
        var thread: PreAgentSchema.ThreadRecord?
        var toolTraceData: Data?
        var reasoningData: Data?
        var metadataData: Data?
        var modelName: String?
        var modelID: String?
        var thinkingWasOn: Bool? = nil
        var toolsWereOn: Bool? = nil
        var attachmentsData: Data?
        var origin: String?
        var failureData: Data?
        var memoryUpdatesData: Data?
        var memoryHitsData: Data?
        var skillProposalsData: Data?
        var injectedContext: String? = nil
        var sentRoundsData: Data? = nil
        var writtenText: String? = nil
        @Relationship(deleteRule: .nullify, inverse: \PreAgentSchema.ArtifactRecord.message)
        var artifacts: [PreAgentSchema.ArtifactRecord] = []

        init(id: UUID, role: String, content: String, date: Date) {
            self.id = id
            self.roleRaw = role
            self.content = content
            self.createdAt = date
        }
    }

    @Model
    final class ArtifactRecord {
        @Attribute(.unique) var localID: UUID
        var title: String
        var entryPath: String
        var filePaths: [String] = []
        var revision = 1
        var createdAt: Date
        var updatedAt: Date
        var remoteID: String?
        var remoteVersion: Int?
        var visibilityRaw: String?
        var message: PreAgentSchema.MessageRecord?

        init(localID: UUID, title: String, date: Date) {
            self.localID = localID
            self.title = title
            self.entryPath = "index.html"
            self.filePaths = ["index.html"]
            self.createdAt = date
            self.updatedAt = date
        }
    }
}

/// An update must not cost anybody their chats. A store that fails to open is moved aside and the user starts empty, so
/// this goes through `StoreOpening`, as the launch does, and expects no note.
@MainActor
struct AgentStoreFixtureTests {
    private let date = Date(timeIntervalSince1970: 1_000)

    private func saveOldStore(at url: URL, threadID: UUID, replyID: UUID) throws {
        let old = try ModelContainer(
            for: PreAgentSchema.ThreadRecord.self, PreAgentSchema.MessageRecord.self, DecisionRunRecord.self, MemoryRecord.self,
            AgentRunRecord.self, SkillRecord.self, PreAgentSchema.ArtifactRecord.self, SavedDecisionApp.self,
            configurations: ModelConfiguration(url: url))
        let context = ModelContext(old)
        let thread = PreAgentSchema.ThreadRecord(id: threadID, title: "Old chat", date: date)
        thread.instructions = "Be short"
        thread.toolSnapshot = ["web_search"]
        context.insert(thread)
        let question = PreAgentSchema.MessageRecord(id: UUID(), role: "user", content: "Old question", date: date)
        let reply = PreAgentSchema.MessageRecord(id: replyID, role: "assistant", content: "Old answer", date: date.addingTimeInterval(1))
        let artifact = PreAgentSchema.ArtifactRecord(localID: UUID(), title: "Chart", date: date)
        context.insert(question)
        context.insert(reply)
        context.insert(artifact)
        (question.thread, reply.thread) = (thread, thread)
        artifact.message = reply
        context.insert(AgentRunRecord(threadID: threadID, messageID: replyID, modelID: "apple/foundation", now: date))
        try context.save()
    }

    @Test func aStoreSavedBeforeAgentsOpensWithItsChatsAndTakesAgents() throws {
        let url = makeTempDirectory().appending(path: "default.store")
        let threadID = UUID(), replyID = UUID()
        try saveOldStore(at: url, threadID: threadID, replyID: replyID)

        let outcome = try StoreOpening.open(at: url)
        #expect(outcome.note == nil, "a note means the old chats were moved aside")
        let context = ModelContext(outcome.container)
        let thread = try #require(try context.fetch(FetchDescriptor<ThreadRecord>()).first)
        #expect(thread.id == threadID && thread.title == "Old chat" && thread.isPinned && thread.instructions == "Be short")
        #expect(thread.toolSnapshot == ["web_search"] && thread.agentID == nil)
        #expect(thread.orderedMessages.map(\.content) == ["Old question", "Old answer"])
        #expect(thread.messages.first(where: { $0.id == replyID })?.artifacts.map(\.title) == ["Chart"])
        #expect(try context.fetch(FetchDescriptor<AgentRunRecord>()).map(\.messageID) == [replyID])

        // The new tables and the new field work in the old file.
        let store = AgentStore(context: context)
        #expect(store.agents.isEmpty)
        var draft = store.newDraft()
        draft.name = "Bot"
        let agent = try store.create(draft)
        try store.addMemory("Likes tea", for: agent.id)
        thread.agentID = agent.id
        try context.save()
    }

    /// The file is read again, by a second launch, with what the first one added.
    @Test func theUpdatedStoreOpensAgain() throws {
        let url = makeTempDirectory().appending(path: "default.store")
        let threadID = UUID()
        try saveOldStore(at: url, threadID: threadID, replyID: UUID())
        do {
            let first = AgentStore(context: ModelContext(try StoreOpening.open(at: url).container))
            var draft = first.newDraft()
            draft.name = "Bot"
            try first.create(draft)
        }
        let second = try StoreOpening.open(at: url)
        let context = ModelContext(second.container)
        #expect(second.note == nil && AgentStore(context: context).agents.map(\.name) == ["Bot"])
        #expect(try context.fetch(FetchDescriptor<ThreadRecord>()).map(\.id) == [threadID])
    }
}
