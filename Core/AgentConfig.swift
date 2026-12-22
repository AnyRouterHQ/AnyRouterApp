import Foundation

/// An agent's setup: the `config` document of `docs/research/persistent-agents.md`, version 1. Keys this version does not
/// know are kept in `other` and written back, so an older app never drops what a newer one stored.
struct AgentConfig: Hashable, Sendable {
    static let version = 1

    /// The outcome the agent is responsible for.
    var goal = ""
    var instructions = ""
    /// The tools the agent may use, by name. Nil means the app's default tools.
    var toolNames: [String]? = nil
    /// AnyRouter connections, by id. The accounts themselves stay on AnyRouter.
    var mcpConnectionIds: [String] = []
    /// The model for a background run when the agent's own model cannot run there.
    var fallbackModelRef: String? = nil
    var maxRunsPerDay = 24
    var maxToolRounds = 8
    /// "Save to AnyRouter". Off keeps everything about the agent on this device.
    var sync = true
    var other: [String: JSONValue] = [:]
}

extension AgentConfig {
    private enum Key: String, CaseIterable {
        case version, goal, instructions, toolNames, mcpConnectionIds, fallbackModelRef, maxRunsPerDay, maxToolRounds, sync
    }

    /// A missing key, or one of another type, reads as its default.
    init(document: [String: JSONValue]) {
        self.init()
        func value(_ key: Key) -> JSONValue? { document[key.rawValue] }
        func strings(_ key: Key) -> [String]? { value(key)?.array.map { $0.compactMap(\.string) } }
        if let text = value(.goal)?.string { goal = text }
        if let text = value(.instructions)?.string { instructions = text }
        toolNames = strings(.toolNames)
        if let ids = strings(.mcpConnectionIds) { mcpConnectionIds = ids }
        fallbackModelRef = value(.fallbackModelRef)?.string
        if let limit = value(.maxRunsPerDay)?.number { maxRunsPerDay = Int(limit: limit) }
        if let limit = value(.maxToolRounds)?.number { maxToolRounds = Int(limit: limit) }
        if let isOn = value(.sync)?.bool { sync = isOn }
        let known = Set(Key.allCases.map(\.rawValue))
        other = document.filter { !known.contains($0.key) }
        // A document of a later version keeps its number: this app changes only the keys it knows.
        if let version = value(.version)?.number, version > Double(Self.version) { other[Key.version.rawValue] = .number(version) }
    }

    var document: [String: JSONValue] {
        let known: [Key: JSONValue] = [
            .version: .number(Double(Self.version)),
            .goal: .string(goal),
            .instructions: .string(instructions),
            .toolNames: toolNames.map(Self.list) ?? .null,
            .mcpConnectionIds: Self.list(mcpConnectionIds),
            .fallbackModelRef: fallbackModelRef.map { .string($0) } ?? .null,
            .maxRunsPerDay: .number(Double(maxRunsPerDay)),
            .maxToolRounds: .number(Double(maxToolRounds)),
            .sync: .bool(sync),
        ]
        var document = other
        for (key, value) in known where document[key.rawValue] == nil { document[key.rawValue] = value }
        return document
    }

    private static func list(_ strings: [String]) -> JSONValue { .array(strings.map { .string($0) }) }
}

private extension Int {
    /// JSON numbers are doubles, and `Int(_:)` traps on one that does not fit.
    init(limit value: Double) { self = Int(Swift.min(Swift.max(value.rounded(), 0), 1_000_000)) }
}

/// Paused refuses new runs: it is the switch that stops an agent everywhere.
enum AgentStatus: String, Codable, CaseIterable, Sendable {
    case active, paused
}

/// The server's caps. The app checks them first, so a limit is said while the user types and not at the next sync. Lengths
/// are UTF-16 units, as the server counts them.
enum AgentLimits {
    static let nameLength = 120
    static let descriptionLength = 2_000
    static let setupBytes = 64 * 1024
    static let memoryLength = 2_000
    static let memoryItems = 500
    static let schedules = 10
    static let scheduleTitleLength = 120
    static let schedulePromptLength = 4_000
    static let intervalMinutes = 60
    static let intervalMinutesMax = 366 * 24 * 60
    static let runsPerDay = 200
    static let runSummaryLength = 2_000
    static let deviceNameLength = 120

    /// The start of `text` that fits. A character is never cut in two.
    static func clip(_ text: String, to limit: Int) -> String {
        var length = 0
        return String(text.prefix { character in
            length += character.utf16.count
            return length <= limit
        })
    }
}
