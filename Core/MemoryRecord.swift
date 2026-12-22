import Foundation
import SwiftData

enum MemoryKind: String, Codable, CaseIterable, Sendable {
    case profile, preference, fact, note, chatSummary
}

enum MemoryOrigin: String, Codable, CaseIterable, Sendable {
    case typedInSettings, askedInChat, extracted, modelTool
}

/// Where the content came from, which decides where it may go: `deviceOnly` came from a chat with a model that runs
/// on this device and stays off cloud models unless the user allows it.
enum MemoryScope: String, Codable, CaseIterable, Sendable {
    case everywhere, deviceOnly
}

struct MemoryUpdate: Codable, Equatable, Sendable, Identifiable {
    enum Outcome: Codable, Equatable, Sendable {
        case saved
        case alreadySaved
        case refused(String)
        case removed
        case undone
    }

    /// The memory item of an agent that the update is about, instead of one of the app's own memories.
    struct AgentItem: Codable, Equatable, Sendable {
        var agentID: String
        var id: String
        var kind: String
        var source: AgentMemorySource
        /// All agents share it, those of `accountID` when it has one.
        var isShared: Bool?
        var accountID: String?
        /// The item's own mark (`AgentMemoryItem.readOutside`), for a removed one that comes back.
        var readOutside: Bool?
    }

    var id: UUID
    var memoryID: UUID?
    var text: String
    var outcome: Outcome
    var kind: MemoryKind?
    var scope: MemoryScope?
    var agentItem: AgentItem?

    init(
        id: UUID = UUID(), memoryID: UUID? = nil, text: String, outcome: Outcome, kind: MemoryKind? = nil,
        scope: MemoryScope? = nil, agentItem: AgentItem? = nil
    ) {
        self.id = id
        self.memoryID = memoryID
        self.text = text
        self.outcome = outcome
        self.kind = kind
        self.scope = scope
        self.agentItem = agentItem
    }
}

struct MemoryHit: Codable, Equatable, Sendable {
    var memoryID: UUID
    var text: String
}

@Model final class MemoryRecord {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    /// One short statement, at most 280 characters; a chat summary at most 600 (`MemoryStore` enforces it).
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
    /// The chat that this was saved in had read text that is neither the user's nor the app's (`OutsideText`). Nil for an item
    /// typed in Settings and for one saved before this was noted.
    var readOutside: Bool?

    init(
        id: UUID = UUID(), kind: MemoryKind, text: String, origin: MemoryOrigin, scope: MemoryScope,
        sourceThreadID: UUID? = nil, sourceMessageID: UUID? = nil, readOutside: Bool? = nil, now: Date = Date()
    ) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.text = text
        self.originRaw = origin.rawValue
        self.scopeRaw = scope.rawValue
        self.sourceThreadID = sourceThreadID
        self.sourceMessageID = sourceMessageID
        self.readOutside = readOutside
        self.createdAt = now
        self.updatedAt = now
    }

    /// An unknown raw value reads as a note: the one kind that is always safe to show and keep.
    var kind: MemoryKind {
        get { MemoryKind(rawValue: kindRaw) ?? .note }
        set { kindRaw = newValue.rawValue }
    }

    /// An unknown raw value reads as typed in Settings, the origin that claims nothing about a chat.
    var origin: MemoryOrigin {
        get { MemoryOrigin(rawValue: originRaw) ?? .typedInSettings }
        set { originRaw = newValue.rawValue }
    }

    /// An unknown raw value reads as `deviceOnly`, the scope that keeps the item off cloud models.
    var scope: MemoryScope {
        get { MemoryScope(rawValue: scopeRaw) ?? .deviceOnly }
        set { scopeRaw = newValue.rawValue }
    }

    var mayHoldOutsideText: Bool { readOutside ?? (origin != .typedInSettings) }

    /// The person wrote it: in Settings, or as a "remember that …" of their own. A pinned note is text of a reply. An origin
    /// that this version does not know is not theirs.
    var isUsersWords: Bool {
        guard !mayHoldOutsideText else { return false }
        return originRaw == MemoryOrigin.typedInSettings.rawValue
            || originRaw == MemoryOrigin.askedInChat.rawValue && kind != .note
    }

    var lastTouched: Date { lastUsedAt ?? createdAt }
}
