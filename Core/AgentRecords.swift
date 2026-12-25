import Foundation
import SwiftData

/// Whose an agent or a shared memory item is, beside an account id and nil for this device only.
enum AgentOwner {
    /// The signed-in account, before its id is known. The first sync writes the id; a sign-out before that makes the
    /// record local, so it never goes to the next account.
    static let unclaimed = ""
}

/// A record that a sync sends by itself.
protocol AgentSaved: AnyObject {
    var updatedAt: Date { get }
    var isDirty: Bool { get }
    /// `updatedAt` of the version that AnyRouter refused because it is too large. Local only.
    var tooLargeEdit: Date? { get set }
}

extension AgentSaved {
    /// The record stays on this device as it is, and is not sent again before the next edit.
    var isTooLarge: Bool { isDirty && tooLargeEdit == updatedAt }
}

extension AgentInstanceRecord: AgentSaved {}
extension AgentMemoryItem: AgentSaved {}
extension AgentInstanceRun: AgentSaved {}
extension AgentScheduleRecord: AgentSaved {}

enum AgentMemoryScope: String, Codable, CaseIterable, Sendable {
    /// Belongs to one agent.
    case agent
    /// Shared by all of the user's agents.
    case user
}

/// Who wrote a memory item. The Memory page shows it, because an agent may have read untrusted text before it wrote.
enum AgentMemorySource: String, Codable, CaseIterable, Sendable {
    case user, agent, tidy
}

/// One fact an agent remembers. It reaches a model as data, never as instructions.
@Model final class AgentMemoryItem {
    @Attribute(.unique) var id: String
    /// The agent it was written under. A `user` item keeps it as its origin; nil once that agent is deleted.
    var agentID: String?
    var scopeRaw: String
    var kind: String
    var text: String
    var sourceRaw: String
    var createdAt: Date
    var updatedAt: Date
    /// Non-nil while a delete is waiting to reach the server. The text is erased at once.
    var deletedAt: Date?
    var isDirty: Bool = true
    /// `updatedAt` of the server's copy this record last held. Nil until the item has reached the server.
    var baseUpdatedAt: Int64?
    /// For a shared item, the account that was signed in when it was written; nil when nobody was. An item with an owner is
    /// shown, used and sent only while that account is signed in.
    var accountID: String?
    /// Written under an agent that is not saved to AnyRouter: a shared item does not leave through another agent.
    var isLocalOnly: Bool = false
    var tooLargeEdit: Date?
    /// The agent had read text that is neither the user's nor the app's when it saved this (`OutsideText`). Nil when that is not
    /// known, as for an item of another device: AnyRouter does not keep it. Local only.
    var readOutside: Bool?

    init(
        id: String = UUID().uuidString.lowercased(), agentID: String?, scope: AgentMemoryScope, kind: String, text: String,
        source: AgentMemorySource, accountID: String? = nil, isLocalOnly: Bool = false, readOutside: Bool? = nil, now: Date = Date()
    ) {
        self.id = id
        self.agentID = agentID
        self.scopeRaw = scope.rawValue
        self.kind = kind
        self.text = text
        self.sourceRaw = source.rawValue
        self.accountID = accountID
        self.isLocalOnly = isLocalOnly
        self.readOutside = readOutside
        self.createdAt = now
        self.updatedAt = now
    }

    /// An unknown raw value reads as the narrow scope, which shows the item to one agent only.
    var scope: AgentMemoryScope { AgentMemoryScope(rawValue: scopeRaw) ?? .agent }
    /// The agent saved it for itself, so it may change or delete it unasked. A scope or a source that a newer version made
    /// counts as somebody else's.
    var isAgentsOwn: Bool {
        let own = [AgentMemorySource.agent.rawValue, AgentMemorySource.tidy.rawValue]
        return scopeRaw == AgentMemoryScope.agent.rawValue && own.contains(sourceRaw)
    }
    /// An unknown raw value reads as written by the agent, the source that is trusted least.
    var source: AgentMemorySource { AgentMemorySource(rawValue: sourceRaw) ?? .agent }
    var mayHoldOutsideText: Bool { readOutside ?? (source != .user) }
}

enum AgentRunTrigger: String, Codable, CaseIterable, Sendable {
    case message, manual, schedule
}

/// The state of one run of an agent. `AgentRunStatus` is the finer state of the reply it writes.
enum AgentInstanceRunStatus: String, Codable, CaseIterable, Sendable {
    case running, done, failed, cancelled
    case waitingApproval = "waiting_approval"

    /// A final run does not change again.
    var isFinal: Bool { self == .done || self == .failed || self == .cancelled }
}

/// Why a run failed, as `errorCode` on the wire.
enum AgentRunFailure: String, Codable, CaseIterable, Sendable {
    case dailyLimit = "run_limit"
    case toolRoundLimit = "tool_round_limit"
    case modelUnavailable = "model_unavailable"
    case offline
    case signedOut = "signed_out"
    case noCredit = "no_credit"
    /// iOS ended the time of the app, twice for a run of a schedule.
    case outOfTime = "out_of_time"
    case toolsUnavailable = "tools_unavailable"
    case other
}

/// One run of an agent, as the run history shows it. The messages are in the agent's chat; nothing of them is here.
@Model final class AgentInstanceRun {
    @Attribute(.unique) var id: String
    var agentID: String
    var triggerRaw: String
    var scheduleID: String?
    /// The slot a scheduled run is for. With `scheduleID` it is the claim that keeps a second device from running it.
    var dueAt: Date?
    var statusRaw: String
    var modelRef: String?
    var deviceID: String?
    var deviceName: String?
    var summary: String?
    var errorCode: String?
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    /// Nil when nothing was billed for the run, as with a model on this device.
    var costUSD: Double?
    var toolCalls: Int = 0
    var startedAt: Date
    var updatedAt: Date
    var endedAt: Date?
    /// The reply in the agent's chat. Local only: nil for a run of another device.
    var messageID: UUID?
    var isDirty: Bool = true
    /// Whether AnyRouter has the run, so the next change is an update and not a start.
    var isOnServer: Bool = false
    /// The run has its slot and has not started, or iOS cut it short and it starts over. Local only.
    var isReserved: Bool = false
    /// Tries that reached a model and were taken back. The tokens and the cost of the run have them in it. Local only.
    var cutShort: Int = 0
    var tooLargeEdit: Date?
    /// The request of a channel that this run works for. AnyRouter does not hear of such a run. Local only.
    var channelRequestID: String?
    /// The task that this run is a turn of (`AgentTaskRecord.id`). AnyRouter gets the run without it. Local only.
    var agentTaskID: String?
    /// A scheduled run that found nothing to tell the user. Local only.
    var isNothingNew: Bool = false

    init(
        id: String = UUID().uuidString.lowercased(), agentID: String, trigger: AgentRunTrigger, scheduleID: String? = nil,
        dueAt: Date? = nil, modelRef: String? = nil, now: Date = Date()
    ) {
        self.id = id
        self.agentID = agentID
        self.triggerRaw = trigger.rawValue
        self.scheduleID = scheduleID
        self.dueAt = dueAt
        self.statusRaw = AgentInstanceRunStatus.running.rawValue
        self.modelRef = modelRef
        self.startedAt = now
        self.updatedAt = now
    }

    /// An unknown raw value reads as started by hand.
    var trigger: AgentRunTrigger { AgentRunTrigger(rawValue: triggerRaw) ?? .manual }

    /// An unknown raw value reads as failed: a run this build cannot place is not shown as working or as done.
    var status: AgentInstanceRunStatus {
        get { AgentInstanceRunStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }

    /// Nil when the run did not fail. A code this version does not know reads as `other`.
    var failure: AgentRunFailure? {
        get { errorCode.map { AgentRunFailure(rawValue: $0) ?? .other } }
        set { errorCode = newValue?.rawValue }
    }
}

/// When an agent wakes, and what it is asked then. The time is "not before": iOS decides when an app may run.
@Model final class AgentScheduleRecord {
    @Attribute(.unique) var id: String
    var agentID: String
    var title: String
    var prompt: String
    var ruleJSON: Data?
    /// An IANA name, such as "Asia/Ho_Chi_Minh". Clock times follow it wherever the device is.
    var timeZoneID: String
    var isEnabled: Bool
    var lastRunAt: Date?
    var createdAt: Date
    var updatedAt: Date
    /// Slots up to this moment are not due (`AgentScheduleTiming.activeFrom`). Local only.
    var activeFrom: Date
    /// Non-nil while a delete is waiting to reach the server.
    var deletedAt: Date?
    var isDirty: Bool = true
    /// `updatedAt` of the server's copy this record last held. Nil until the schedule has reached the server.
    var baseUpdatedAt: Int64?
    var tooLargeEdit: Date?
    /// The slot that cannot run here because this device does not have a tool or the model. Another one of the user may.
    /// Local only.
    var heldSlot: Date?
    /// The names of the tools that `heldSlot` waits for. Nil when it is the model.
    var heldTools: String?

    init(
        id: String = UUID().uuidString.lowercased(), agentID: String, title: String, prompt: String, rule: AgentScheduleRule?,
        timeZoneID: String, isEnabled: Bool = true, now: Date = Date()
    ) {
        self.id = id
        self.agentID = agentID
        self.title = title
        self.prompt = prompt
        self.ruleJSON = rule.flatMap { try? JSONEncoder().encode($0) }
        self.timeZoneID = timeZoneID
        self.isEnabled = isEnabled
        self.createdAt = now
        self.updatedAt = now
        self.activeFrom = now
    }

    /// Nil for a rule this version cannot read. Such a schedule is kept as it is and never runs here.
    var rule: AgentScheduleRule? {
        get { ruleJSON.flatMap { try? JSONDecoder().decode(AgentScheduleRule.self, from: $0) } }
        set { ruleJSON = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// The rule as it is on the wire, also one this version cannot read.
    var ruleDocument: JSONValue? {
        get { ruleJSON.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } }
        set { ruleJSON = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// Nil when the schedule never comes due: off, deleted, or with a rule or a time zone this device does not know.
    var timing: AgentScheduleTiming? {
        guard isEnabled, deletedAt == nil, let rule, let timeZone = TimeZone(identifier: timeZoneID) else { return nil }
        return AgentScheduleTiming(
            rule: rule, timeZone: timeZone, createdAt: createdAt, activeFrom: activeFrom, lastRunAt: lastRunAt)
    }

    /// The slot that waits to run, or else the next one. A date at or before `now` means it runs as soon as it can.
    func nextDue(at now: Date = Date()) -> Date? {
        timing.flatMap { $0.dueSlot(at: now) ?? $0.nextSlot(after: now) }
    }
}
