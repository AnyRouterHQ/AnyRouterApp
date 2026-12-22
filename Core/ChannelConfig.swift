import Foundation

/// An agent's place in a channel.
struct ChannelMember: Hashable, Sendable {
    var since: Date
    /// It may read what was written before it joined.
    var canSeeEarlier = false
    var usesOwnMemory = false
    /// The user agreed that what is written in the channel goes to this agent's cloud model.
    var allowsCloud = false
    var other: [String: JSONValue] = [:]
}

extension ChannelMember {
    private enum Key: String, CaseIterable { case since, canSeeEarlier, usesOwnMemory, allowsCloud }

    /// Without a date it joined now, so it sees nothing earlier.
    init(document: [String: JSONValue], now: Date) {
        func isOn(_ key: Key) -> Bool { document[key.rawValue] == .bool(true) }
        since = document[Key.since.rawValue]?.number.map { Date(timeIntervalSince1970: $0 / 1_000) } ?? now
        (canSeeEarlier, usesOwnMemory, allowsCloud) = (isOn(.canSeeEarlier), isOn(.usesOwnMemory), isOn(.allowsCloud))
        let known = Set(Key.allCases.map(\.rawValue))
        other = document.filter { !known.contains($0.key) }
    }

    var document: [String: JSONValue] {
        var document = other
        document[Key.since.rawValue] = .number((since.timeIntervalSince1970 * 1_000).rounded())
        document[Key.canSeeEarlier.rawValue] = .bool(canSeeEarlier)
        document[Key.usesOwnMemory.rawValue] = .bool(usesOwnMemory)
        document[Key.allowsCloud.rawValue] = .bool(allowsCloud)
        return document
    }
}

/// The `config` document of a channel. Keys this version does not know are kept and written back.
struct ChannelConfig: Hashable, Sendable {
    /// By the id of the agent, so members that two devices add both stay.
    var members: [String: ChannelMember] = [:]
    var moneyLimitUSD = 0.1
    var requestsPerDay = 12
    var other: [String: JSONValue] = [:]
}

extension ChannelConfig {
    private enum Key: String, CaseIterable { case members, moneyLimitUsd, requestsPerDay }

    /// A missing key, or one of another type, reads as its default.
    init(document: [String: JSONValue], now: Date = Date()) {
        self.init()
        if case .object(let stored)? = document[Key.members.rawValue] {
            members = stored.compactMapValues { $0.object.map { ChannelMember(document: $0, now: now) } }
        }
        if let limit = document[Key.moneyLimitUsd.rawValue]?.number { moneyLimitUSD = max(0, limit) }
        if let limit = document[Key.requestsPerDay.rawValue]?.number { requestsPerDay = Int(min(max(limit, 0), 1_000)) }
        let known = Set(Key.allCases.map(\.rawValue))
        other = document.filter { !known.contains($0.key) }
    }

    var document: [String: JSONValue] {
        var document = other
        document[Key.members.rawValue] = .object(members.mapValues { .object($0.document) })
        document[Key.moneyLimitUsd.rawValue] = .number(moneyLimitUSD)
        document[Key.requestsPerDay.rawValue] = .number(Double(requestsPerDay))
        return document
    }
}
