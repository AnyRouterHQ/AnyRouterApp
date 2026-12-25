import Foundation
import SwiftData

/// One step of a task, as the bot wrote it down.
struct AgentTaskStep: Codable, Equatable, Sendable {
    var title: String
    var isDone: Bool
}

/// What the bot asked of the user with its newest reply.
enum AgentTaskFlag: String, Codable, CaseIterable, Sendable {
    case question, review
}

/// Work that a bot does in a chat of its own (`ThreadRecord.agentTaskID`), so the user can go on in the bot's chat. Each turn
/// is a run (`AgentInstanceRun.agentTaskID`). How the task goes is read from its newest run and never kept here
/// (`AgentTaskLogic.state`). Local only.
@Model final class AgentTaskRecord {
    @Attribute(.unique) var id: String
    var agentID: String
    var title: String
    var stepsJSON: Data?
    var flagRaw: String?
    /// What the bot asks, in its words.
    var question: String?
    /// The reply that set the flag. With a newer reply the flag is over.
    var flaggedReplyID: UUID?
    /// The reply in the bot's chat that started the task. Nil when the user did.
    var startedByMessageID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString.lowercased(), agentID: String, title: String, startedByMessageID: UUID? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.agentID = agentID
        self.title = title
        self.startedByMessageID = startedByMessageID
        self.createdAt = now
        self.updatedAt = now
    }

    var steps: [AgentTaskStep] {
        get { stepsJSON.flatMap { try? JSONDecoder().decode([AgentTaskStep].self, from: $0) } ?? [] }
        set { stepsJSON = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var flag: AgentTaskFlag? {
        get { flagRaw.flatMap(AgentTaskFlag.init) }
        set { flagRaw = newValue?.rawValue }
    }
}
