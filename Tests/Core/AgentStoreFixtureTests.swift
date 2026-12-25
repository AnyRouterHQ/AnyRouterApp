import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The chat store as version 0.1.15 saved it, the last release before persistent agents: `ThreadRecord` without `agentID`
/// and none of the agent tables. The records that changed since, and those they relate to, are copied here with every
/// stored field. Nested like a `VersionedSchema`, so the entity names stay the app's own.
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
    final class MemoryRecord {
        @Attribute(.unique) var id: UUID
        var kindRaw: String
        var text: String
        var originRaw: String
        var scopeRaw: String
        var sourceThreadID: UUID?
        var sourceMessageID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var lastUsedAt: Date?
        var useCount: Int = 0
        var embedding: Data?
        var embeddingModel: String?

        init(text: String, origin: String, date: Date) {
            self.id = UUID()
            self.kindRaw = "fact"
            self.text = text
            self.originRaw = origin
            self.scopeRaw = "everywhere"
            self.createdAt = date
            self.updatedAt = date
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

/// The four tables of an agent as version 0.1.16 saved them, the first release that had them, with every stored field.
enum FirstAgentSchema {
    @Model
    final class AgentInstanceRecord {
        @Attribute(.unique) var id: String
        var name: String
        var detailDescription: String?
        var icon: String?
        var modelRef: String?
        var statusRaw: String = "active"
        var configJSON: Data?
        var metadataJSON: Data?
        var authConfigured: Bool
        var authHint: String?
        var createdAt: Date
        var updatedAt: Date
        var isDirty: Bool
        var deletedAt: Date?
        var lastSyncedAt: Date?
        var baseJSON: Data?
        var accountID: String?
        var memorySince: Int64 = 0
        var isCopyDeletionPending: Bool = false

        init(id: String, name: String, date: Date) {
            self.id = id
            self.name = name
            self.authConfigured = false
            self.createdAt = date
            self.updatedAt = date
            self.isDirty = true
        }
    }

    @Model
    final class AgentMemoryItem {
        @Attribute(.unique) var id: String
        var agentID: String?
        var scopeRaw: String
        var kind: String
        var text: String
        var sourceRaw: String
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool = true
        var baseUpdatedAt: Int64?
        var accountID: String?
        var isLocalOnly: Bool = false

        init(id: String, agentID: String, text: String, date: Date) {
            self.id = id
            self.agentID = agentID
            self.scopeRaw = "agent"
            self.kind = "fact"
            self.text = text
            self.sourceRaw = "user"
            self.createdAt = date
            self.updatedAt = date
        }
    }

    @Model
    final class AgentInstanceRun {
        @Attribute(.unique) var id: String
        var agentID: String
        var triggerRaw: String
        var scheduleID: String?
        var dueAt: Date?
        var statusRaw: String
        var modelRef: String?
        var deviceID: String?
        var deviceName: String?
        var summary: String?
        var errorCode: String?
        var inputTokens: Int = 0
        var outputTokens: Int = 0
        var costUSD: Double?
        var toolCalls: Int = 0
        var startedAt: Date
        var updatedAt: Date
        var endedAt: Date?
        var messageID: UUID?
        var isDirty: Bool = true
        var isOnServer: Bool = false
        var isReserved: Bool = false

        init(id: String, agentID: String, date: Date) {
            self.id = id
            self.agentID = agentID
            self.triggerRaw = "schedule"
            self.statusRaw = "done"
            self.startedAt = date
            self.updatedAt = date
        }
    }

    @Model
    final class AgentScheduleRecord {
        @Attribute(.unique) var id: String
        var agentID: String
        var title: String
        var prompt: String
        var ruleJSON: Data?
        var timeZoneID: String
        var isEnabled: Bool
        var lastRunAt: Date?
        var createdAt: Date
        var updatedAt: Date
        var activeFrom: Date
        var deletedAt: Date?
        var isDirty: Bool = true
        var baseUpdatedAt: Int64?

        init(id: String, agentID: String, prompt: String, date: Date) {
            self.id = id
            self.agentID = agentID
            self.title = "Daily"
            self.prompt = prompt
            self.timeZoneID = "UTC"
            self.isEnabled = true
            self.createdAt = date
            self.updatedAt = date
            self.activeFrom = date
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
            for: PreAgentSchema.ThreadRecord.self, PreAgentSchema.MessageRecord.self, DecisionRunRecord.self,
            PreAgentSchema.MemoryRecord.self, AgentRunRecord.self, SkillRecord.self, PreAgentSchema.ArtifactRecord.self,
            SavedDecisionApp.self,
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
        context.insert(PreAgentSchema.MemoryRecord(text: "Has a cat", origin: "typedInSettings", date: date))
        context.insert(PreAgentSchema.MemoryRecord(text: "Likes tea", origin: "modelTool", date: date.addingTimeInterval(1)))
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
        #expect(thread.toolSnapshot == ["web_search"] && thread.agentID == nil && thread.isListed)
        #expect(thread.messages.count(where: { $0.authorID == nil && $0.addresseeID == nil }) == 2)
        #expect(thread.orderedMessages.map(\.content) == ["Old question", "Old answer"])
        #expect(thread.messages.first(where: { $0.id == replyID })?.artifacts.map(\.title) == ["Chart"])
        #expect(try context.fetch(FetchDescriptor<AgentRunRecord>()).map(\.messageID) == [replyID])
        let memories = try MemoryStore(context: context).all()
        #expect(memories.map(\.text) == ["Has a cat", "Likes tea"] && memories.map(\.readOutside) == [nil, nil])
        #expect(memories.map(\.mayHoldOutsideText) == [false, true])

        // The new tables and the new field work in the old file.
        let store = AgentStore(context: context)
        #expect(store.agents.isEmpty)
        var draft = store.newDraft()
        draft.name = "Bot"
        let agent = try store.create(draft)
        try store.addMemory("Likes tea", for: agent.id)
        thread.agentID = agent.id
        let channel = ChannelRecord(name: "Trip", topic: "Lisbon", leadID: agent.id)
        let request = ChannelRequestRecord(channelID: channel.id, questionID: UUID())
        context.insert(channel)
        context.insert(request)
        context.insert(ChannelTaskRecord(requestID: request.id, kind: .answer, position: 0, ownerID: agent.id))
        context.insert(ChannelNoteRecord(channelID: channel.id, text: "By train"))
        let work = ThreadRecord(title: "Work")
        (work.channelID, work.taskID) = (channel.id, "t")
        context.insert(work)
        thread.messages.first?.authorID = agent.id
        let task = AgentTaskRecord(agentID: agent.id, title: "Lunch")
        context.insert(task)
        thread.agentTaskID = task.id
        try context.save()
        #expect(store.chat(ofAgentTask: task.id)?.id == threadID && !thread.isListed)
        #expect(store.channels.map(\.name) == ["Trip"] && store.chat(ofTask: "t")?.title == "Work")
    }

    /// The fields that came after 0.1.16 start out empty, and nothing that was there is lost, also what had not been sent. The
    /// chats are those of the release before, which only lack the id of the agent.
    @Test func anAgentThatTheFirstReleaseSavedKeepsEverything() throws {
        let url = makeTempDirectory().appending(path: "default.store")
        let messageID = UUID(), later = date.addingTimeInterval(60)
        do {
            let old = try ModelContainer(
                for: PreAgentSchema.ThreadRecord.self, PreAgentSchema.MessageRecord.self, DecisionRunRecord.self,
                PreAgentSchema.MemoryRecord.self, AgentRunRecord.self, SkillRecord.self, PreAgentSchema.ArtifactRecord.self,
                SavedDecisionApp.self, FirstAgentSchema.AgentInstanceRecord.self,
                FirstAgentSchema.AgentMemoryItem.self, FirstAgentSchema.AgentInstanceRun.self, FirstAgentSchema.AgentScheduleRecord.self,
                configurations: ModelConfiguration(url: url))
            let context = ModelContext(old)
            let agent = FirstAgentSchema.AgentInstanceRecord(id: "a", name: "Bot", date: date)
            (agent.modelRef, agent.accountID, agent.memorySince) = ("apple/foundation", "user_a", 7_000)
            (agent.configJSON, agent.baseJSON) = (Data(#"{"goal":"Watch the news"}"#.utf8), Data("{}".utf8))
            let item = FirstAgentSchema.AgentMemoryItem(id: "m", agentID: "a", text: "Likes tea", date: date)
            item.baseUpdatedAt = 6_000
            let run = FirstAgentSchema.AgentInstanceRun(id: "r", agentID: "a", date: date)
            (run.scheduleID, run.dueAt, run.endedAt, run.messageID) = ("s", date, later, messageID)
            (run.inputTokens, run.costUSD, run.summary) = (90, 0.5, "All well.")
            let schedule = FirstAgentSchema.AgentScheduleRecord(id: "s", agentID: "a", prompt: "Look for news", date: date)
            schedule.ruleJSON = try JSONEncoder().encode(AgentScheduleRule.interval(minutes: 60))
            schedule.lastRunAt = later
            context.insert(agent)
            context.insert(item)
            context.insert(run)
            context.insert(schedule)
            context.insert(PreAgentSchema.ThreadRecord(id: UUID(), title: "Old chat", date: date))
            try context.save()
        }

        let outcome = try StoreOpening.open(at: url)
        #expect(outcome.note == nil, "a note means the old store was moved aside")
        let context = ModelContext(outcome.container)
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        #expect(agent.id == "a" && agent.name == "Bot" && agent.modelRef == "apple/foundation" && agent.isDirty)
        #expect(agent.setup.goal == "Watch the news" && agent.accountID == "user_a" && agent.memorySince == 7_000)
        #expect(agent.baseJSON == Data("{}".utf8) && agent.createdAt == date)
        #expect(agent.memoryDeletes == 0 && agent.memoryListedAt == nil && agent.tidiedAt == nil && agent.tidiedNotesJSON == nil)
        let item = try #require(try context.fetch(FetchDescriptor<AgentMemoryItem>()).first)
        #expect(item.text == "Likes tea" && item.agentID == "a" && item.baseUpdatedAt == 6_000 && item.isDirty && !item.isTooLarge)
        #expect(item.readOutside == nil)
        let run = try #require(try context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(run.scheduleID == "s" && run.dueAt == date && run.endedAt == later && run.messageID == messageID && run.isDirty)
        #expect(run.inputTokens == 90 && run.costUSD == 0.5 && run.summary == "All well." && run.status == .done)
        #expect(run.cutShort == 0 && !run.isTooLarge && run.channelRequestID == nil && run.agentTaskID == nil)
        #expect(!run.isNothingNew)
        #expect(AgentStore(context: context).taskItems.map(\.id) == ["r"], "an old run is in Tasks")
        let schedule = try #require(try context.fetch(FetchDescriptor<AgentScheduleRecord>()).first)
        #expect(schedule.rule == .interval(minutes: 60) && schedule.lastRunAt == later && schedule.activeFrom == date)
        #expect(schedule.prompt == "Look for news" && schedule.isEnabled && schedule.isDirty)
        #expect(schedule.heldSlot == nil && schedule.heldTools == nil && !schedule.isTooLarge)
        #expect(try context.fetch(FetchDescriptor<ThreadRecord>()).map(\.title) == ["Old chat"])

        // The new fields can be written to the old rows.
        (agent.memoryDeletes, agent.tidiedAt, agent.tooLargeEdit) = (3, later, later)
        (item.tooLargeEdit, run.cutShort, run.tooLargeEdit, run.channelRequestID) = (later, 1, later, "q")
        run.agentTaskID = "k"
        (schedule.heldSlot, schedule.heldTools, schedule.tooLargeEdit) = (later, "look_up", later)
        try context.save()
        let kept = try ModelContext(outcome.container).fetch(FetchDescriptor<AgentInstanceRecord>())
        #expect(kept.map(\.memoryDeletes) == [3])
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
