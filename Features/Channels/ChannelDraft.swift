import Foundation

/// What the user fills in for a channel.
struct ChannelDraft: Equatable, Sendable {
    var name = ""
    var topic = ""
    var leadID: String?
    /// By the id of the bot, the lead included.
    var members: [String: ChannelMember] = [:]
    var moneyLimitUSD = ChannelConfig().moneyLimitUSD

    init() {}

    @MainActor init(_ channel: ChannelRecord) {
        (name, topic, leadID) = (channel.name, channel.topic, channel.leadID)
        (members, moneyLimitUSD) = (channel.setup.members, channel.setup.moneyLimitUSD)
    }

    /// Trimmed, or the reason why it cannot be saved. A bot that was deleted meanwhile falls out.
    func validated(bots: Set<String>) throws -> (draft: ChannelDraft, leadID: String) {
        var clean = self
        clean.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.members = members.filter { bots.contains($0.key) }
        guard !clean.name.isEmpty else { throw ChannelStoreError.nameMissing }
        for (text, limit) in [(clean.name, AgentLimits.nameLength), (clean.topic, AgentLimits.descriptionLength)]
        where text.utf16.count > limit { throw AgentStoreError.tooLong(limit: limit) }
        guard ChannelLimits.members.contains(clean.members.count) else { throw ChannelStoreError.memberCount }
        guard let leadID, clean.members[leadID] != nil else { throw ChannelStoreError.leadMissing }
        return (clean, leadID)
    }
}

enum ChannelStoreError: Error, Equatable, LocalizedError {
    case notFound, nameMissing, memberCount, leadMissing, messageEmpty, paused, notMember
    case dailyLimit(Int)

    var errorDescription: String? {
        switch self {
        case .notFound: "This channel no longer exists."
        case .nameMissing: "Give the channel a name."
        case .memberCount:
            "Choose \(ChannelLimits.members.lowerBound) to \(ChannelLimits.members.upperBound) bots for the channel."
        case .leadMissing: "Choose the bot that leads the channel."
        case .messageEmpty: "Write a message first."
        case .paused: "This channel is paused. Resume it first."
        case .notMember: "This bot is not in the channel."
        case .dailyLimit(let limit): "This channel reached its limit of \(limit) messages in 24 hours."
        }
    }
}
