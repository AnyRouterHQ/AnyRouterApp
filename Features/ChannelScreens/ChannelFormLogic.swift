import Foundation

/// What a person chooses for a channel, and what the app says about it.
enum ChannelFormLogic {
    static let symbol = "bubble.left.and.bubble.right"
    /// Per request, in dollars.
    static let moneyLimits = [0.05, 0.1, 0.25, 0.5, 1]
    static let dailyLimits = [6, 12, 24, 48]

    /// The choices, with the value that is set when it is none of them.
    static func choices<Value: Comparable>(_ known: [Value], with current: Value) -> [Value] {
        known.contains(current) ? known : (known + [current]).sorted()
    }

    static func money(_ dollars: Double) -> String {
        dollars.formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
    }

    /// A name for the channel until the user writes a better one.
    static func name(for topic: String) -> String {
        topic.allSatisfy(\.isWhitespace) ? "" : ThreadListLogic.title(fromFirstMessage: topic.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func hasRoom(_ draft: ChannelDraft) -> Bool { draft.members.count < ChannelLimits.members.upperBound }

    static func canSave(_ draft: ChannelDraft) -> Bool { (try? draft.validated(bots: Set(draft.members.keys))) != nil }

    /// Puts a bot in or takes it out. `order` is how the bots are listed: the first one that is left leads when the lead goes.
    static func toggle(_ id: String, in draft: inout ChannelDraft, order: [String], now: Date) {
        if draft.members.removeValue(forKey: id) == nil {
            guard hasRoom(draft) else { return }
            draft.members[id] = ChannelMember(since: now)
        }
        if draft.leadID.flatMap({ draft.members[$0] }) == nil { draft.leadID = order.first { draft.members[$0] != nil } }
    }

    /// Everything that the user agrees to when bots with a cloud model work in a channel. Nil without such a bot.
    static func cloudNote(_ names: [String]) -> String? {
        guard let first = names.first else { return nil }
        guard names.count > 1 else {
            return "\(first) works in the cloud. What you and the bots write here goes to AnyRouter and to the company that runs its model."
        }
        return "\(names.formatted(.list(type: .and))) work in the cloud. What you and the bots write here goes to AnyRouter and to the companies that run their models."
    }

    /// How a channel works, before its first message.
    static func hello(lead: String, others: [String]) -> String {
        guard !others.isEmpty else { return "\(lead) leads." }
        return "\(lead) leads. It asks \(others.formatted(.list(type: .and))) for help and gives you one answer."
    }

    /// Why a bot cannot be taken out now. Nil when it can.
    static func whyStays(isLead: Bool, members: Int) -> String? {
        if members <= ChannelLimits.members.lowerBound { return "A channel needs two bots. Add another one first." }
        return isLead ? "This bot leads the channel. Let another one lead first." : nil
    }
}

/// What a channel needs from its user before it can work, or before all of its bots can.
enum ChannelNotice: Equatable {
    /// The name of the one bot that is left, nil when none is.
    case tooFew(left: String?)
    case leadGone
    case paused
    case needsAgreement(id: String, name: String)

    /// Nothing can be sent until it is settled.
    var blocks: Bool { if case .needsAgreement = self { false } else { true } }

    var text: String {
        switch self {
        case .tooFew(let name?): "Only \(name) is left. A channel needs two bots."
        case .tooFew(nil): "The bots of this channel are gone. Add two to go on."
        case .leadGone: "The bot that led this channel is gone. Who should lead now?"
        case .paused: "This channel is paused."
        case .needsAgreement(_, let name): "\(name) works in the cloud and waits for your OK."
        }
    }

    /// `members` are the bots that are left, `unagreed` those that may not use their cloud model yet.
    static func make(
        isPaused: Bool, leadID: String, members: [ChannelMentionLogic.Bot], unagreed: [ChannelMentionLogic.Bot]
    ) -> ChannelNotice? {
        if members.count < ChannelLimits.members.lowerBound { return .tooFew(left: members.first?.name) }
        if !members.contains(where: { $0.id == leadID }) { return .leadGone }
        if isPaused { return .paused }
        return unagreed.first.map { .needsAgreement(id: $0.id, name: $0.name) }
    }
}
