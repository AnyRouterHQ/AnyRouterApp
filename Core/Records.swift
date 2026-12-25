import Foundation
import SwiftData

/// Where a thread's title came from. A title the user set is never replaced.
enum TitleSource: String, Sendable {
    case firstMessage
    case generated
    case user
}

@Model
final class ThreadRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var isPinned: Bool
    /// Archived chats leave the sidebar and the search list; "Archived chats" in View all keeps them. A default, so existing stores migrate.
    var isArchived: Bool = false
    var modelID: String?
    var thinkingEnabled: Bool = false
    var toolsDisabled: Bool = false
    /// Instructions for this chat only. They replace the global custom instructions. Optional so existing stores migrate.
    var instructions: String?
    /// Stretches of this chat folded into summaries, as JSON. The messages stay. Optional so existing stores migrate.
    var compactionData: Data?
    @Transient private var blobCache = DecodedBlobs()
    /// Messages typed while a reply streamed, as JSON (`MessageQueue`). Optional so existing stores migrate.
    var queueData: Data?
    /// `TitleSource` raw value. Optional so existing stores migrate; a chat stored before titles had a source counts as the user's.
    var titleSourceRaw: String?
    /// The memory items this chat puts in its prompt, with their text, as JSON, frozen at its first send (agent design 2.4,
    /// agent v2 U8).
    /// Optional so existing stores migrate.
    var profileSnapshotData: Data?
    var memoryOff: Bool = false
    /// The cloud model's working notes for this chat, as JSON (`notes` tool, agent design 4). They stay with the chat, so
    /// the next turn still has them. Optional so existing stores migrate.
    var notesData: Data?
    /// The names of the tools this chat offers, in the order its first message listed them; a tool added later joins at the
    /// end (agent v2 U7). The order a provider caches stays the same from message to message. A default keeps old stores working.
    var toolSnapshot: [String] = []
    /// A device chat's picked tools (agent v2 U23), and how many compactions the chat had when they were picked: a
    /// compaction starts the prompt over, so the next message picks again. Defaults keep old stores working.
    var toolPick: [String] = []
    var toolPickCompactions = 0
    /// The files and tool results that the user took out of the context: they stay in the chat, and the model does not read
    /// them (`ContextUseLogic`). A default keeps old stores working.
    var leftOut: [String] = []
    /// The agent this chat belongs to (`AgentInstanceRecord.id`), nil for a plain chat. Optional so existing stores migrate.
    var agentID: String?
    /// The channel whose messages these are (`ChannelRecord.id`). Optional so existing stores migrate.
    var channelID: String?
    /// The task of a channel that is done in this chat (`ChannelTaskRecord.id`). Optional so existing stores migrate.
    var taskID: String?
    /// The task of a bot that is done in this chat (`AgentTaskRecord.id`). Optional so existing stores migrate.
    var agentTaskID: String?
    @Relationship(deleteRule: .cascade, inverse: \MessageRecord.thread)
    var messages: [MessageRecord] = []

    init(id: UUID = UUID(), title: String = "New chat", createdAt: Date = Date(),
         isPinned: Bool = false, modelID: String? = nil) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.isPinned = isPinned
        self.modelID = modelID
    }

    /// Every list and search of chats asks this. A channel's chats are shown by the channel, and a task's by Tasks.
    var isListed: Bool { channelID == nil && taskID == nil && agentTaskID == nil }

    var titleSource: TitleSource {
        get { titleSourceRaw.flatMap(TitleSource.init(rawValue:)) ?? .user }
        set { titleSourceRaw = newValue.rawValue }
    }

    var queue: MessageQueue {
        get { StoredJSON.value(MessageQueue.self, data: queueData, cache: blobCache, key: "queue") ?? MessageQueue() }
        set { queueData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var notes: [String] {
        get { StoredJSON.value([String].self, data: notesData, cache: blobCache, key: "notes") ?? [] }
        set { notesData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var profileSnapshot: [MemoryProfileLogic.Frozen]? {
        get { StoredJSON.value([MemoryProfileLogic.Frozen].self, data: profileSnapshotData, cache: blobCache, key: "profile") }
        set { profileSnapshotData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var compactions: [Compaction] {
        get { StoredJSON.value([Compaction].self, data: compactionData, cache: blobCache, key: "compactions") ?? [] }
        set { compactionData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    /// Messages in creation order, as a model reads them. A failed reply with no text is left out: it holds nothing to read.
    var orderedMessages: [ModelMessage] {
        messages.filter { $0.failureData == nil || !$0.content.isEmpty }.sorted { $0.createdAt < $1.createdAt }.map(\.chatMessage)
    }
}

@Model
final class MessageRecord {
    @Attribute(.unique) var id: UUID
    var roleRaw: String
    var content: String
    var createdAt: Date
    var thread: ThreadRecord?
    /// Tool calls of an assistant reply as JSON. Display only: it is never sent back to a model.
    /// Optional so existing stores migrate without a mapping.
    var toolTraceData: Data?
    /// What the model thought before it answered, as JSON. Display only. Optional so existing stores migrate without a mapping.
    var reasoningData: Data?
    /// Who served this reply, cost and speed, as JSON. Optional so existing stores migrate without a mapping.
    var metadataData: Data?
    /// Display name of the model that wrote this reply. Optional so existing stores migrate.
    var modelName: String?
    var modelID: String?
    /// Whether the thread's thinking switch was on when this reply was sent, and its Tools (Task mode) switch: the chat
    /// events ("Thinking on", "Task mode on") compare them reply to reply. Nil on replies stored before they were recorded.
    var thinkingWasOn: Bool? = nil
    var toolsWereOn: Bool? = nil
    /// Attachments of a user message as JSON. Optional so existing stores migrate without a mapping.
    var attachmentsData: Data?
    /// Where a user message came from: `clipboardOrigin` for a quick action on a copy,
    /// `choiceOrigin` for a tapped choice or a follow-up question, whose words a model wrote. Optional so existing stores migrate.
    var origin: String?
    /// `MessageAuthorship` of a user message. Nil, as in older stores, counts as text from somewhere else.
    var authorshipRaw: String?
    /// Why this reply did not finish, as JSON. Optional so existing stores migrate without a mapping.
    var failureData: Data?
    /// What this turn saved to memory, as JSON (`MemoryUpdate`). Optional so existing stores migrate.
    var memoryUpdatesData: Data?
    /// The memories recalled for this reply's question, as JSON (`MemoryHit`). Optional so existing stores migrate.
    var memoryHitsData: Data?
    /// Skills the model proposed in this reply, as JSON (`SkillProposal`). Optional so existing stores migrate.
    var skillProposalsData: Data?
    /// What this reply changed in the app and which pages it offers, as JSON (`AppControlTrace`). Optional so existing stores
    /// migrate.
    var appControlData: Data?
    /// What was put in front of this question when it was sent (agent v2 U6): web results, recalled memories, a device
    /// skill's steps and the @mention hint. Every later request sends it again byte for byte. Nil keeps old stores working.
    var injectedContext: String? = nil
    /// The rounds this reply's tool run sent in its last request, then its answer as a round without calls, as JSON
    /// (agent v2 U5b). The next turn on the same model sends them again. Nil for a reply without a run and for older ones.
    var sentRoundsData: Data? = nil
    @Transient private var blobCache = DecodedBlobs()
    var writtenText: String? = nil
    /// In a channel, the agent that wrote this and the agent that the user wrote it to (`AgentInstanceRecord.id`). Optional so
    /// existing stores migrate.
    var authorID: String?
    var addresseeID: String?
    /// The artifacts this reply made. A deleted reply leaves them; `ThreadActions` decides what goes with a chat.
    @Relationship(deleteRule: .nullify, inverse: \ArtifactRecord.message)
    var artifacts: [ArtifactRecord] = []

    static let clipboardOrigin = "clipboard"
    static let choiceOrigin = "choice"
    var fromClipboard: Bool { origin == Self.clipboardOrigin }

    init(id: UUID = UUID(), role: ModelMessage.Role, content: String, createdAt: Date = Date(),
         modelName: String? = nil, modelID: String? = nil) {
        self.id = id
        self.roleRaw = role.rawValue
        self.content = content
        self.createdAt = createdAt
        self.modelName = modelName
        self.modelID = modelID
    }

    convenience init(_ message: ModelMessage) {
        self.init(id: message.id, role: message.role, content: message.content, createdAt: message.createdAt)
        self.attachments = message.attachments
    }

    var role: ModelMessage.Role {
        get { ModelMessage.Role(rawValue: roleRaw) ?? .assistant }
        set { roleRaw = newValue.rawValue }
    }

    var attachments: [ChatAttachment] {
        get { StoredJSON.value([ChatAttachment].self, data: attachmentsData, cache: blobCache, key: "attachments") ?? [] }
        set { attachmentsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var metadata: ResponseMetadata? {
        get { StoredJSON.value(ResponseMetadata.self, data: metadataData, cache: blobCache, key: "metadata") }
        set { metadataData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var reasoning: ReasoningTrace? {
        get { StoredJSON.value(ReasoningTrace.self, data: reasoningData, cache: blobCache, key: "reasoning") }
        set { reasoningData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var failure: ReplyFailure? {
        get { StoredJSON.value(ReplyFailure.self, data: failureData, cache: blobCache, key: "failure") }
        set { failureData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var memoryHits: [MemoryHit] {
        get { StoredJSON.value([MemoryHit].self, data: memoryHitsData, cache: blobCache, key: "memoryHits") ?? [] }
        set { memoryHitsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var skillProposals: [SkillProposal] {
        get { StoredJSON.value([SkillProposal].self, data: skillProposalsData, cache: blobCache, key: "skills") ?? [] }
        set { skillProposalsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var memoryUpdates: [MemoryUpdate] {
        get { StoredJSON.value([MemoryUpdate].self, data: memoryUpdatesData, cache: blobCache, key: "memoryUpdates") ?? [] }
        set { memoryUpdatesData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var appControl: AppControlTrace {
        get { StoredJSON.value(AppControlTrace.self, data: appControlData, cache: blobCache, key: "appControl") ?? AppControlTrace() }
        set { appControlData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var authorship: MessageAuthorship? {
        get { authorshipRaw.flatMap(MessageAuthorship.init) }
        set { authorshipRaw = newValue?.rawValue }
    }

    var toolSteps: [ToolStep] {
        get { StoredJSON.value([ToolStep].self, data: toolTraceData, cache: blobCache, key: "tools") ?? [] }
        set { toolTraceData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var sentRounds: [AgentRound] {
        get { StoredJSON.value([AgentRound].self, data: sentRoundsData, cache: blobCache, key: "rounds") ?? [] }
        set { sentRoundsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var chatMessage: ModelMessage {
        ModelMessage(id: id, role: role, content: content, createdAt: createdAt, attachments: attachments)
    }
}

extension ModelContainer {
    static func anyRouter(inMemory: Bool = false, storeURL: URL? = nil) throws -> ModelContainer {
        let configuration = storeURL.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(
            for: ThreadRecord.self, MessageRecord.self, DecisionRunRecord.self, MemoryRecord.self, AgentRunRecord.self, SkillRecord.self,
            ArtifactRecord.self, SavedDecisionApp.self, AgentInstanceRecord.self, AgentMemoryItem.self, AgentInstanceRun.self,
            AgentScheduleRecord.self, ChannelRecord.self, ChannelRequestRecord.self, ChannelTaskRecord.self, ChannelNoteRecord.self,
            AgentTaskRecord.self,
            configurations: configuration
        )
    }
}
