import Foundation

/// What the user is asked before a tool that is not read-only runs.
struct ToolApprovalRequest: Sendable, Equatable {
    var serverName: String
    var spec: ToolSpec
    var call: ToolCall
    /// Why a tool that normally runs unasked is asking now. Such a request cannot be "always allowed".
    var reason: String?
    /// The full addresses the user never wrote, when that is the reason.
    var urls: [String] = []
    /// A first-use note about a public web service: the answer can be kept for that service, so the note shows once.
    /// No other request is remembered: a write or external call asks every time (D28, LA1).
    var canRemember = false
    /// The bot that asks, nil in a plain chat.
    var botName: String?
    /// Set for a bot that works on a task of a channel.
    var asker: ChannelAsker?
    /// Set when the call changes the app itself. The card then shows this and not the arguments.
    var change: AppChange?
}

/// Where a request comes from that the user did not ask for in a chat.
struct ChannelAsker: Sendable, Equatable {
    var channelID: String
    var channelName: String
    /// The bot that gave out the task. Nil when the user's message went to the bot as it is.
    var askedBy: String?
    /// The bot had read text that is neither the user's nor the app's.
    var readOutside: Bool
}

/// Asks the user. The chat UI implements this with a sheet; it suspends until the user decides.
protocol ToolApproving: Sendable {
    func decide(_ request: ToolApprovalRequest) async -> ToolDecision
}

/// Which public web services the user agreed to send tool text to. UserDefaults is thread-safe, so the host can read it
/// off the main actor. Older builds also kept "Always allow" grants for tools that write or call out; those are gone
/// (D28, LA1: such a call asks every time), and the first store made after an update deletes what they left.
final class ToolPermissionStore: @unchecked Sendable {
    static let removedAlwaysAllowKey = "integrations.alwaysAllow"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.removeObject(forKey: Self.removedAlwaysAllowKey)
    }

    private static let agreedKey = "integrations.agreedSources"

    /// The user saw which service a public web tool talks to and accepted it.
    func hasAgreed(serverID: String) -> Bool {
        (defaults.stringArray(forKey: Self.agreedKey) ?? []).contains(serverID)
    }

    func agree(serverID: String) {
        var list = Set(defaults.stringArray(forKey: Self.agreedKey) ?? [])
        list.insert(serverID)
        defaults.set(list.sorted(), forKey: Self.agreedKey)
    }

    func forgetAgreement(serverID: String) {
        let list = (defaults.stringArray(forKey: Self.agreedKey) ?? []).filter { $0 != serverID }
        defaults.set(list, forKey: Self.agreedKey)
    }

}

/// The tools of the connected MCP servers that the user left on, as one `ToolHost`.
struct MCPToolHost: ToolHost {
    struct Entry: Sendable {
        var server: MCPServer
        var tool: MCPTool
        var spec: ToolSpec
        var client: MCPClient
    }

    /// Tool results longer than this are cut so one page scrape cannot fill the model's context.
    static let maxResultCharacters = 20_000

    let specs: [ToolSpec]
    private let entries: [String: Entry]
    private let approver: any ToolApproving
    private let permissions: ToolPermissionStore
    private let timeout: Double

    /// `reserved` are names other tool sources already use (the built-in tools); an MCP tool with such a name gets its server name in front.
    init(
        enabled: [(server: MCPServer, tool: MCPTool)],
        client: (MCPServer) -> MCPClient,
        approver: any ToolApproving,
        permissions: ToolPermissionStore,
        reserved: Set<String> = [],
        timeout: Double = 45
    ) {
        self.timeout = timeout
        let names = Self.uniqueNames(for: enabled, reserved: reserved)
        var entries: [String: Entry] = [:]
        var specs: [ToolSpec] = []
        for (index, item) in enabled.enumerated() {
            let spec = ToolSpec(
                name: names[index],
                title: item.tool.title ?? item.tool.annotations?.title,
                description: item.tool.description ?? item.tool.displayName,
                schema: JSONSchema(item.tool.inputSchema),
                // A custom server's read-only hint is only a hint: it must not skip the user's approval.
                isReadOnly: item.server.skipsApproval(item.tool)
            )
            specs.append(spec)
            entries[spec.name] = Entry(server: item.server, tool: item.tool, spec: spec, client: client(item.server))
        }
        self.specs = specs
        self.entries = entries
        self.approver = approver
        self.permissions = permissions
    }

    func sourceID(forTool name: String) -> String? { entries[name]?.server.id }

    func execute(_ call: ToolCall) async -> ToolResult {
        func failure(_ text: String) -> ToolResult {
            ToolResult(callID: call.id, name: call.name, text: text, isError: true)
        }
        guard let entry = entries[call.name] else { return failure("Unknown tool: \(call.name).") }
        guard let given = Self.arguments(from: call.argumentsJSON) else {
            return failure("The arguments are not a JSON object.")
        }
        let arguments = ToolSourceCatalog.completing(given, serverID: entry.server.id, tool: entry.tool.name)

        if let recipient = ToolSourceCatalog.recipient(forServerID: entry.server.id),
            !permissions.hasAgreed(serverID: entry.server.id) {
            let request = ToolApprovalRequest(
                serverName: recipient.name, spec: entry.spec, call: call,
                reason: "\(recipient.name) (\(recipient.site)) receives what this tool sends, such as your search words. Your AnyRouter sign-in is never sent.",
                canRemember: true)
            switch await approver.decide(request) {
            case .deny: return failure(ToolResult.deniedText)
            case .alwaysAllow: permissions.agree(serverID: entry.server.id)
            case .allowOnce: break
            }
        }

        if !entry.spec.isReadOnly, await approver.decide(ToolApprovalRequest(serverName: entry.server.name, spec: entry.spec, call: call)) == .deny {
            return failure(ToolResult.deniedText)
        }

        let client = entry.client
        let toolName = entry.tool.name
        // The deadline starts after approval: waiting for the user does not count.
        return await toolResult(for: call, deadline: timeout, { try await client.callTool(name: toolName, arguments: arguments) }) { result in
            ToolResult(callID: call.id, name: call.name, text: Self.clip(result.text), isError: result.isError)
        }
    }

    /// Empty text means no arguments. Anything but a JSON object is rejected.
    static func arguments(from json: String) -> JSONValue? {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .object([:]) }
        guard let value = JSONValue.parse(trimmed), value.object != nil else { return nil }
        return value
    }

    static func clip(_ text: String, limit: Int = MCPToolHost.maxResultCharacters) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n[Result cut at \(limit) characters.]"
    }

    /// The server that runs a tool, as the user knows it.
    func serverName(for toolName: String) -> String? { entries[toolName]?.server.name }

    /// Model APIs want `[A-Za-z0-9_-]{1,64}` and unique names. Two servers may both have `search`; then the
    /// server name is put in front of the tool name.
    static func uniqueNames(for enabled: [(server: MCPServer, tool: MCPTool)], reserved: Set<String> = []) -> [String] {
        let plain = enabled.map { sanitize($0.tool.name) }
        let counts = Dictionary(plain.map { ($0, 1) }, uniquingKeysWith: +)
        var used = reserved
        return enabled.enumerated().map { index, item in
            let alone = counts[plain[index]] == 1 && !reserved.contains(plain[index])
            var name = alone ? plain[index] : sanitize("\(item.server.name)__\(item.tool.name)")
            var suffix = 2
            let base = name.prefix(60)
            while used.contains(name) {
                name = "\(base)_\(suffix)"
                suffix += 1
            }
            used.insert(name)
            return name
        }
    }

    static func sanitize(_ name: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        let mapped = String(name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        let trimmed = String(mapped.prefix(64))
        return trimmed.isEmpty ? "tool" : trimmed
    }
}
