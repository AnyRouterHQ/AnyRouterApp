import Foundation

/// The row of a channel in the Bots list. It has the parts of a bot's row, so both are sorted and drawn in the same way.
enum ChannelListLogic {
    struct Facts: Equatable {
        var isPaused = false
        /// The request that goes on, or was the last one.
        var request: ChannelRequestStatus?
        /// The bot at work, or the lead.
        var worker = ""
        var lastText: String?
        /// Nil for the user.
        var lastAuthor: String?
        var topic = ""
        var bots = 0
    }

    static func status(_ facts: Facts) -> AgentListLogic.Status {
        if facts.isPaused { return .paused }
        return switch facts.request {
        case .waitingApproval: .waiting
        case .queued, .planning, .working, .answering: .running
        case .interrupted, .done, .failed, .cancelled, nil: .idle
        }
    }

    static func line(_ facts: Facts) -> String {
        if facts.isPaused { return "Paused" }
        switch facts.request {
        case .waitingApproval: return "\(facts.worker) needs your answer"
        case .planning: return "\(facts.worker) is making a plan"
        case .queued, .working, .answering: return "\(facts.worker) is working"
        case .interrupted: return "Stopped when the app closed"
        case .done, .failed, .cancelled, nil: break
        }
        if let text = facts.lastText { return "\(facts.lastAuthor ?? "You"): \(text)" }
        return facts.topic.isEmpty ? "\(facts.bots) bots" : facts.topic
    }
}
