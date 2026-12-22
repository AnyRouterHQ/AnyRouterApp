import Foundation
import SwiftData

/// A topic that the user and a few agents work on together (`docs/research/bot-channels.md`). Its messages are in a chat of
/// their own (`ThreadRecord.channelID`).
@Model final class ChannelRecord {
    @Attribute(.unique) var id: String
    var name: String
    var topic: String
    /// The agent that plans and answers.
    var leadID: String
    var statusRaw: String = "active"
    var configJSON: Data?
    var createdAt: Date
    var updatedAt: Date

    init(id: String = UUID().uuidString.lowercased(), name: String, topic: String, leadID: String, now: Date = Date()) {
        self.id = id
        self.name = name
        self.topic = topic
        self.leadID = leadID
        self.createdAt = now
        self.updatedAt = now
    }

    /// An unknown raw value reads as paused, the status that runs nothing.
    var status: AgentStatus {
        get { AgentStatus(rawValue: statusRaw) ?? .paused }
        set { statusRaw = newValue.rawValue }
    }

    /// Members and limits. Writing it keeps the keys this version does not know.
    var setup: ChannelConfig {
        get {
            guard let configJSON, let document = try? JSONDecoder().decode([String: JSONValue].self, from: configJSON) else {
                return ChannelConfig()
            }
            return ChannelConfig(document: document)
        }
        set { configJSON = try? JSONEncoder().encode(newValue.document) }
    }

    /// The lead first, the others in the order they joined. The place in this list is the letter that a plan uses.
    var memberIDs: [String] {
        let joined = setup.members.sorted { ($0.value.since, $0.key) < ($1.value.since, $1.key) }.map(\.key)
        return joined.filter { $0 == leadID } + joined.filter { $0 != leadID }
    }
}

enum ChannelRequestStatus: String, CaseIterable, Sendable {
    /// Another request of the channel goes first.
    case queued
    case planning, working, answering
    case waitingApproval = "waiting_approval"
    /// The app closed while it was at work. It goes on when the user says so.
    case interrupted
    case done, failed, cancelled

    /// A final request does not change again.
    var isFinal: Bool { self == .done || self == .failed || self == .cancelled }
}

/// Why a request ended without all of its work, or without an answer of the lead.
enum ChannelFailure: String, CaseIterable, Sendable {
    case moneyLimit = "money_limit"
    case timeLimit = "time_limit"
    case stepLimit = "step_limit"
    /// The lead, or the agent the user named, cannot work now. `ChannelRequestRecord.away` says why.
    case botAway = "bot_away"
    /// The results stand as they are, because nobody could put them together.
    case answerFailed = "answer_failed"
    /// Nobody wrote anything.
    case noResult = "no_result"
}

/// Why an agent of a channel cannot work now.
enum ChannelAbsence: String, Error, CaseIterable, Sendable {
    case deleted, paused, offline
    case otherAccount = "other_account"
    case dailyLimit = "run_limit"
    case signedOut = "signed_out"
    case modelUnavailable = "model_unavailable"
    /// The user has not agreed yet that what is written in the channel goes to a cloud model.
    case cloudNotAgreed = "cloud_not_agreed"
    case toolsUnavailable = "tools_unavailable"
}

/// One message of the user in a channel and all the work it starts.
@Model final class ChannelRequestRecord {
    @Attribute(.unique) var id: String
    var channelID: String
    var statusRaw: String
    /// The user's message in the channel's chat.
    var questionID: UUID
    /// The answer in the channel's chat, once there is one.
    var answerID: UUID?
    /// The agent the user named. It answers alone, without a plan.
    var addresseeID: String?
    /// The plan is made, or none is needed.
    var hasPlan: Bool = false
    /// The run of the lead: the plan and the answer count as one.
    var leadRunID: String?
    /// The agents that were left out, as JSON.
    var awayJSON: Data?
    /// The answer, or something it was made from, may repeat text that is neither the user's nor the app's (`OutsideText`).
    var readOutside: Bool = false
    var steps: Int = 0
    /// The approvals the user was asked for.
    var cards: Int = 0
    /// Seconds of work, without the time that a question waited for the user.
    var workedSeconds: Double = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    /// The part of the tokens that cloud models used.
    var cloudTokens: Int = 0
    var costUSD: Double = 0
    var failureRaw: String?
    var createdAt: Date
    var endedAt: Date?

    init(
        id: String = UUID().uuidString.lowercased(), channelID: String, questionID: UUID, addresseeID: String? = nil, now: Date = Date()
    ) {
        self.id = id
        self.channelID = channelID
        self.questionID = questionID
        self.addresseeID = addresseeID
        self.hasPlan = addresseeID != nil
        self.statusRaw = ChannelRequestStatus.queued.rawValue
        self.createdAt = now
    }

    /// An unknown raw value reads as failed: a request that this build cannot place does not go on.
    var status: ChannelRequestStatus {
        get { ChannelRequestStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }

    var failure: ChannelFailure? {
        get { failureRaw.flatMap(ChannelFailure.init(rawValue:)) }
        set { failureRaw = newValue?.rawValue }
    }

    /// Why each agent that was left out could not work, by its id. A reason that this version does not know is left out.
    var away: [String: ChannelAbsence] {
        get {
            guard let awayJSON, let raw = try? JSONDecoder().decode([String: String].self, from: awayJSON) else { return [:] }
            return raw.compactMapValues(ChannelAbsence.init(rawValue:))
        }
        set { awayJSON = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue.mapValues(\.rawValue)) }
    }
}

enum ChannelTaskKind: String, Sendable {
    /// One line of the plan. The lead reads its result.
    case part
    /// What it writes is the answer of the channel.
    case answer
}

enum ChannelTaskState: String, CaseIterable, Sendable {
    case planned, running
    case waitingApproval = "waiting_approval"
    case done, failed, skipped, cancelled

    var isFinal: Bool { self != .planned && self != .running && self != .waitingApproval }
}

/// What one agent does for a request. It works in a chat of its own (`ThreadRecord.taskID`).
@Model final class ChannelTaskRecord {
    @Attribute(.unique) var id: String
    var requestID: String
    var kindRaw: String
    var position: Int
    var ownerID: String
    /// The agent that gave it out. Nil when the user's message goes to the owner as it is.
    var askedByID: String?
    /// The lead's line, clipped. Empty: the part that fits the owner's goal.
    var instruction: String
    var stateRaw: String
    /// The model of the owner when the work was planned. Work on the same model runs together, so it loads once.
    var modelRef: String?
    var result: String = ""
    /// What it was given, or read, had text in it that is neither the user's nor the app's (`OutsideText`).
    var readOutside: Bool = false
    /// The owner may use what it remembers. Set from the member when the work starts.
    var usesOwnMemory: Bool = false
    var runID: String?

    init(
        id: String = UUID().uuidString.lowercased(), requestID: String, kind: ChannelTaskKind, position: Int, ownerID: String,
        askedByID: String? = nil, instruction: String = "", modelRef: String? = nil, readOutside: Bool = false
    ) {
        self.id = id
        self.requestID = requestID
        self.kindRaw = kind.rawValue
        self.position = position
        self.ownerID = ownerID
        self.askedByID = askedByID
        self.instruction = instruction
        self.stateRaw = ChannelTaskState.planned.rawValue
        self.modelRef = modelRef
        self.readOutside = readOutside
    }

    var isAnswer: Bool { kindRaw == ChannelTaskKind.answer.rawValue }

    /// An unknown raw value reads as failed: work that this build cannot place does not start.
    var state: ChannelTaskState {
        get { ChannelTaskState(rawValue: stateRaw) ?? .failed }
        set { stateRaw = newValue.rawValue }
    }
}

/// Something that all agents of a channel may read. It reaches a model as data, never as instructions.
@Model final class ChannelNoteRecord {
    @Attribute(.unique) var id: String
    var channelID: String
    var text: String
    /// The agent that wrote it, nil for the user.
    var authorID: String?
    var taskID: String?
    var readOutside: Bool = false
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString.lowercased(), channelID: String, text: String, authorID: String? = nil, taskID: String? = nil,
        readOutside: Bool = false, now: Date = Date()
    ) {
        self.id = id
        self.channelID = channelID
        self.text = text
        self.authorID = authorID
        self.taskID = taskID
        self.readOutside = readOutside
        self.createdAt = now
        self.updatedAt = now
    }
}
