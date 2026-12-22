import Foundation

/// What a person types to make or change an agent. The form edits a draft; `AgentStore` checks and writes it.
struct AgentDraft: Equatable, Sendable {
    var name = ""
    var summary = ""
    /// An SF Symbol name. Nil shows the default agent symbol.
    var icon: String?
    /// A `ModelDescriptor.id`. A new agent starts on Apple's model on this device.
    var modelRef: String? = AppleFoundationEngine.modelID
    /// Goal, instructions, tools, limits and "Save to AnyRouter" (`setup.sync`).
    var setup = AgentConfig()

    init(sync: Bool = false) { setup.sync = sync }

    @MainActor init(_ record: AgentInstanceRecord) {
        name = record.name
        summary = record.detailDescription ?? ""
        icon = record.icon
        modelRef = record.modelRef
        setup = record.setup
    }

    func validated() throws -> AgentDraft {
        var clean = self
        clean.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.name.isEmpty else { throw AgentStoreError.nameMissing }
        guard clean.name.count <= AgentLimits.nameLength else { throw AgentStoreError.tooLong(limit: AgentLimits.nameLength) }
        guard clean.summary.count <= AgentLimits.descriptionLength else {
            throw AgentStoreError.tooLong(limit: AgentLimits.descriptionLength)
        }
        return clean
    }

    @MainActor func write(to record: AgentInstanceRecord) {
        record.name = name
        record.detailDescription = summary.isEmpty ? nil : summary
        record.icon = icon
        record.modelRef = modelRef
        record.setup = setup
    }
}

struct AgentScheduleDraft: Equatable, Sendable {
    var title = ""
    /// What the agent is asked when the schedule comes due.
    var prompt = ""
    var rule = AgentScheduleRule.daily(hour: 9, minute: 0)
    var timeZoneID = TimeZone.current.identifier
    var isEnabled = true

    init() {}

    /// Nil when this version cannot read the schedule's rule, so a form never replaces a rule it could not show.
    @MainActor init?(_ record: AgentScheduleRecord) {
        guard let rule = record.rule else { return nil }
        title = record.title
        prompt = record.prompt
        self.rule = rule
        timeZoneID = record.timeZoneID
        isEnabled = record.isEnabled
    }
}

enum AgentStoreError: Error, Equatable, LocalizedError {
    case notReady
    case notFound
    case nameMissing
    case tooLong(limit: Int)
    case memoryEmpty
    case memoryDuplicate
    case memoryFull
    case promptMissing
    case schedulesFull
    case scheduleInvalid
    case paused
    case cannotRunYet
    case notSaved

    var errorDescription: String? {
        switch self {
        case .notReady: "Agents are not ready yet. Try again in a moment."
        case .notFound: "This agent or item no longer exists."
        case .nameMissing: "Give the agent a name."
        case .tooLong(let limit): "That is too long. Keep it to \(limit) characters or fewer."
        case .memoryEmpty: "Write something to remember."
        case .memoryDuplicate: "The agent already remembers that."
        case .memoryFull: "Memory is full (\(AgentLimits.memoryItems) items). Delete one to make room."
        case .promptMissing: "Write what the agent should do."
        case .schedulesFull: "An agent can have \(AgentLimits.schedules) schedules. Delete one to make room."
        case .scheduleInvalid: "Choose a time that is still ahead, at least one day, and an interval of an hour or more."
        case .paused: "This agent is paused. Resume it first."
        case .cannotRunYet: "Agents cannot run by themselves in this version. Open the agent's chat and send a message."
        case .notSaved: "Save this agent to AnyRouter first."
        }
    }
}
