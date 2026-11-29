import Foundation

/// Every tool one chat request may use: the built-in tools, `web_search`, and the MCP tools, behind one `ToolHost`.
struct AgentToolHost: ToolHost {
    static let builtInTimeout: Double = 20
    /// The answer of a listed tool that needs the connection while the device has none (agent v2 U7).
    static let offlineText = "Not available: offline"

    let specs: [ToolSpec]
    private let builtIns: [String: any BuiltInTool]
    private let search: (match: WebSearchBinding.Match, client: MCPClient)?
    /// When set, `fetch_url` tries the AnyRouter scrape tool first and falls back to the on-device fetch.
    private let fetch: (match: WebSearchBinding.Match, client: MCPClient)?
    private let mcp: MCPToolHost?
    /// Tools that stay listed but cannot run now: they answer `offlineText`.
    private let unavailable: Set<String>
    private let builtInTimeout: Double
    private let searchTimeout: Double
    private let approver: (any ToolApproving)?
    /// Asks iOS for a tool's device access; without it a tool that needs one is refused.
    private let permissions: DevicePermissionBroker?
    private let exfiltration: ExfiltrationGuard
    private let profile: ToolProfile
    /// Every tool the host can run, including those the profile left out of `specs`: a call to one still gets the checks.
    private let allSpecs: [ToolSpec]

    /// `approver` is asked in the cases `ExfiltrationGuard` describes; without one such calls are refused.
    init(
        builtIns: [any BuiltInTool],
        search: (match: WebSearchBinding.Match, client: MCPClient)?,
        mcp: MCPToolHost?,
        fetch: (match: WebSearchBinding.Match, client: MCPClient)? = nil,
        unavailable: Set<String> = [],
        builtInTimeout: Double = AgentToolHost.builtInTimeout,
        searchTimeout: Double = 45,
        approver: (any ToolApproving)? = nil,
        permissions: DevicePermissionBroker? = nil,
        exfiltration: ExfiltrationGuard = ExfiltrationGuard(userTexts: []),
        profile: ToolProfile = .full,
        pick: ToolPick? = nil
    ) {
        self.profile = profile
        self.approver = approver
        self.permissions = permissions
        self.exfiltration = exfiltration
        self.builtIns = Dictionary(builtIns.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        self.search = search
        self.mcp = mcp
        self.fetch = fetch
        self.unavailable = unavailable
        self.builtInTimeout = builtInTimeout
        self.searchTimeout = searchTimeout
        var specs = builtIns.map { $0.spec }
        if search != nil { specs.append(WebSearchBinding.spec) }
        specs += mcp?.specs ?? []
        allSpecs = specs
        self.specs = profile.shaped(specs, pick: pick)
    }

    /// Names the built-in tools and `web_search` use, so MCP tools never take them.
    static func reservedNames(builtIns: [any BuiltInTool], hasSearch: Bool) -> Set<String> {
        var names = Set(builtIns.map { $0.name })
        if hasSearch { names.insert(WebSearchBinding.name) }
        return names
    }

    func sourceID(forTool name: String) -> String? {
        if let tool = builtIns[name] { return tool.sourceID }
        if search != nil, name == WebSearchBinding.name { return ToolSourceCatalog.anyRouter.id }
        return mcp?.sourceID(forTool: name)
    }

    func execute(_ call: ToolCall) async -> ToolResult {
        if unavailable.contains(call.name) { return ToolResult(callID: call.id, name: call.name, text: Self.offlineText, isError: true) }
        let request: ToolApprovalRequest?
        do {
            request = try await approvalRequest(for: call)
        } catch {
            return ToolResult(callID: call.id, name: call.name, text: error.localizedDescription, isError: true)
        }
        if let request {
            guard let approver, await approver.decide(request) != .deny else {
                return ToolResult(callID: call.id, name: call.name, text: ToolResult.deniedText, isError: true)
            }
        }
        var result = await run(call, approved: request != nil)
        result.text = profile.clipped(result.text)
        return result
    }

    /// A built-in write or external call, asked every time; or a call that needs no approval of its own but could carry
    /// chat text out: a URL the user never wrote, or a search that repeats a long passage of the chat. MCP tools that
    /// need approval already ask in `MCPToolHost`.
    private func approvalRequest(for call: ToolCall) async throws -> ToolApprovalRequest? {
        if let tool = builtIns[call.name], !tool.sideEffect.isRead, !tool.undoesInsteadOfAsking {
            var note: String?
            if let arguments = MCPToolHost.arguments(from: call.argumentsJSON) { note = try await tool.approvalNote(for: arguments) }
            // A reason keeps "Always allow" off the card and the dialog.
            let reason = note ?? (tool.sideEffect == .write ? "This changes data in the app." : "This sends something outside the app.")
            let receiver = tool.sourceID == ToolSourceCatalog.anyRouter.id ? "AnyRouter" : "This device"
            return ToolApprovalRequest(serverName: receiver, spec: tool.spec, call: call, reason: reason)
        }
        guard let spec = allSpecs.first(where: { $0.name == call.name }), spec.isReadOnly,
            let arguments = MCPToolHost.arguments(from: call.argumentsJSON)
        else { return nil }
        let urls = exfiltration.unsuppliedURLs(in: arguments)
        let reason: String
        if !urls.isEmpty {
            reason = "This address is not in your messages."
        } else if let key = ToolSourceCatalog.queryArgument(forTool: call.name), let query = arguments[key]?.string,
            exfiltration.repeatsUserText(query) {
            reason = "This search repeats a long passage of the chat."
        } else {
            return nil
        }
        let onDevice = builtIns[call.name]?.sourceID == ToolSourceCatalog.device.id && !(call.name == FetchURLTool.toolName && fetch != nil)
        return ToolApprovalRequest(
            serverName: onDevice ? "This device" : (mcp?.serverName(for: call.name) ?? "AnyRouter"), spec: spec, call: call, reason: reason, urls: urls)
    }

    /// Asked before the tool's deadline starts, so the time the user takes on the card and the system prompt is not
    /// counted. The card asks once per call, with no "Always allow": iOS remembers the answer. A call the user just
    /// allowed on its own card goes straight to the system prompt, so one call shows one card.
    private func deviceAccess(
        _ permission: DevicePermission, tool: any BuiltInTool, call: ToolCall, approved: Bool
    ) async -> DevicePermission.Status {
        guard let permissions else { return .notDetermined }
        let approver = self.approver
        let request = ToolApprovalRequest(serverName: "This device", spec: tool.spec, call: call, reason: permission.askSentence)
        return await permissions.status(of: permission) {
            if approved { return true }
            guard let approver else { return false }
            return await approver.decide(request) != .deny
        }
    }

    private func run(_ call: ToolCall, approved: Bool) async -> ToolResult {
        func result(_ text: String, error: Bool) -> ToolResult {
            ToolResult(callID: call.id, name: call.name, text: text, isError: error)
        }
        if call.name == FetchURLTool.toolName, let fetch,
            let url = MCPToolHost.arguments(from: call.argumentsJSON)?["url"]?.string, !url.isEmpty {
            var forwarded = fetch.match.extra
            forwarded[fetch.match.queryKey] = .string(url)
            let client = fetch.client
            let toolName = fetch.match.tool.name
            let arguments: JSONValue = .object(forwarded)
            let timeout = searchTimeout
            let answer = try? await withDeadline(timeout) { try await client.callTool(name: toolName, arguments: arguments) }
            if Task.isCancelled { return result("The tool call was cancelled.", error: true) }
            if let answer, !answer.isError, !answer.text.isEmpty { return result(MCPToolHost.clip(answer.text), error: false) }
            // The scrape failed or came back empty: read the page on the device instead.
        }
        if let tool = builtIns[call.name] {
            guard let arguments = MCPToolHost.arguments(from: call.argumentsJSON) else {
                return result("The arguments are not a JSON object.", error: true)
            }
            if let permission = tool.permission {
                let status = await deviceAccess(permission, tool: tool, call: call, approved: approved)
                if Task.isCancelled { return result("The tool call was cancelled.", error: true) }
                switch status {
                case .granted: break
                case .notDetermined: return result(ToolResult.deniedText, error: true)
                case .denied, .restricted:
                    var refused = result(permission.deniedSentence, error: true)
                    refused.display = .openSettings
                    return refused
                }
            }
            let timeout = builtInTimeout
            do {
                let answer = try await withDeadline(timeout) { try await tool.runOutput(arguments) }
                var done = result(MCPToolHost.clip(answer.text), error: false)
                done.costUSD = answer.costUSD
                done.display = answer.display
                return done
            } catch is CancellationError {
                return result("The tool call was cancelled.", error: true)
            } catch {
                return result(error.localizedDescription, error: true)
            }
        }
        if call.name == WebSearchBinding.name, let search {
            guard let arguments = MCPToolHost.arguments(from: call.argumentsJSON),
                let query = arguments["query"]?.string, !query.isEmpty
            else { return result("Missing the \"query\" argument.", error: true) }
            let client = search.client
            let toolName = search.match.tool.name
            let forwarded: JSONValue = .object([search.match.queryKey: .string(query)])
            let timeout = searchTimeout
            do {
                let answer = try await withDeadline(timeout) { try await client.callTool(name: toolName, arguments: forwarded) }
                return result(MCPToolHost.clip(answer.text), error: answer.isError)
            } catch is CancellationError {
                return result("The tool call was cancelled.", error: true)
            } catch {
                return result(error.localizedDescription, error: true)
            }
        }
        guard let mcp else { return result("Unknown tool: \(call.name).", error: true) }
        return await mcp.execute(call)
    }
}
