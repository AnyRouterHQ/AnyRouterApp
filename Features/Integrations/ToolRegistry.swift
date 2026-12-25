import Foundation
import Observation

struct RegisteredTool: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case builtIn
        case mcp(serverID: String, serverName: String)
    }

    var id: String
    var source: Source
    var name: String
    var title: String
    var description: String
    var schema: JSONSchema
    var needsApproval: Bool
    var enabled: Bool
}

@MainActor @Observable
final class ToolRegistry {
    private static let disabledKey = "tools.disabledBuiltIns"
    private static let sourceKey = "tools.sourceChoices"

    let integrations: IntegrationsStore
    let publicSources: [ToolSource]
    private let builtIns: [any BuiltInTool]
    private let attachmentStore: AttachmentStore
    private let imageReader: any ImageTextReading
    private let folders: WorkspaceFolders
    @ObservationIgnored var decisions: (any DecisionsService)?
    @ObservationIgnored private let defaults: UserDefaults
    private let permissions: DevicePermissionBroker?
    private(set) var disabledBuiltIns: Set<String>
    private(set) var sourceChoices: [String: Bool]

    init(
        integrations: IntegrationsStore,
        builtIns: [any BuiltInTool] = ToolRegistry.standardBuiltIns(),
        publicSources: [ToolSource] = [],
        attachmentStore: AttachmentStore = .shared,
        imageReader: any ImageTextReading = VisionTextReader(),
        defaults: UserDefaults = .standard,
        permissions: DevicePermissionBroker? = nil,
        folders: WorkspaceFolders = .shared
    ) {
        self.integrations = integrations
        self.builtIns = builtIns
        self.attachmentStore = attachmentStore
        self.imageReader = imageReader
        self.publicSources = publicSources
        self.defaults = defaults
        self.permissions = permissions
        self.folders = folders
        disabledBuiltIns = Set(defaults.stringArray(forKey: Self.disabledKey) ?? [])
        sourceChoices = defaults.dictionary(forKey: Self.sourceKey) as? [String: Bool] ?? [:]
    }

    static func standardBuiltIns(session: URLSession = .shared) -> [any BuiltInTool] {
        [FetchURLTool(session: session), CurrentDateTimeTool(), CalculatorTool(),
         WorkspaceListTool(), WorkspaceReadTool(), WorkspaceWriteTool(), WorkspaceEvalTool()]
    }

    func isBuiltInEnabled(_ name: String) -> Bool { !disabledBuiltIns.contains(name) }

    func setBuiltIn(_ name: String, enabled: Bool) {
        if enabled { disabledBuiltIns.remove(name) } else { disabledBuiltIns.insert(name) }
        defaults.set(disabledBuiltIns.sorted(), forKey: Self.disabledKey)
    }

    /// Turns one listed tool on or off: the same switch Settings › Tools shows for it.
    func setTool(_ id: String, on: Bool) {
        guard let tool = tools.first(where: { $0.id == id }) else { return }
        switch tool.source {
        case .builtIn:
            setBuiltIn(tool.name, enabled: on)
        case .mcp(let serverID, _):
            if let source = publicSources.first(where: { $0.server?.id == serverID }), let server = source.server,
                let pin = source.tools.first(where: { $0.name == tool.name }) {
                integrations.setEnabled(on, tool: pin.mcpTool, on: server)
            } else if let server = integrations.servers.first(where: { $0.id == serverID }),
                let live = integrations.state(for: server).tools.first(where: { $0.name == tool.name }) {
                integrations.setEnabled(on, tool: live, on: server)
            }
        }
    }

    var sources: [ToolSource] {
        [ToolSourceCatalog.device] + publicSources + [ToolSourceCatalog.anyRouter]
            + integrations.customServers.map(ToolSourceCatalog.custom)
    }

    /// The sources the composer menu lists: AnyRouter only while the user is signed in.
    var menuSources: [ToolSource] {
        sources.filter { $0.id != ToolSourceCatalog.anyRouter.id || integrations.signedIn }
    }

    func isOn(_ source: ToolSource, modelSource: ModelSource? = nil) -> Bool {
        isOn(source, in: toolSituation(for: modelSource))
    }

    private func toolSituation(for modelSource: ModelSource?) -> ToolSituation {
        // Whatever the switches say: a search that the user switched off is a choice, not a missing one.
        ToolSituation(
            signedIn: integrations.signedIn, modelSource: modelSource,
            hasAnyRouterSearch: WebSearchBinding.find(in: connectedTools) != nil)
    }

    /// `forced` are the sources the user named with @ for this request: on, whatever their switch says. With `only`, no
    /// other source is.
    private func isOn(_ source: ToolSource, in situation: ToolSituation, forced: Set<String> = [], only: Bool = false) -> Bool {
        if forced.contains(source.id) { return true }
        if only { return false }
        return sourceChoices[source.id] ?? source.isOnByDefault(in: situation)
    }

    func setSource(_ source: ToolSource, on: Bool) {
        sourceChoices[source.id] = on
        defaults.set(sourceChoices, forKey: Self.sourceKey)
    }

    private func source(for server: MCPServer) -> ToolSource {
        if server.id == MCPServer.anyRouter.id { return ToolSourceCatalog.anyRouter }
        return publicSources.first { $0.server?.id == server.id } ?? ToolSourceCatalog.custom(server)
    }

    private func activeMCPTools(_ situation: ToolSituation, forced: Set<String> = [], only: Bool = false) -> [(server: MCPServer, tool: MCPTool)] {
        var list = integrations.enabledTools.filter { isOn(source(for: $0.server), in: situation, forced: forced, only: only) }
        for source in publicSources where isOn(source, in: situation, forced: forced, only: only) {
            guard let server = source.server else { continue }
            for pin in source.tools {
                let tool = pin.mcpTool
                if integrations.isEnabled(tool, on: server) { list.append((server: server, tool: tool)) }
            }
        }
        return list
    }

    /// Every built-in tool Settings lists. `read_attachment` and `ocr_image` are listed always but only offered to a model in
    /// a chat with attachments, or with photos.
    var listedBuiltIns: [any BuiltInTool] {
        builtIns + [ReadAttachmentTool(provider: NoAttachments()), OCRImageTool(images: [])]
    }

    var searchMatch: WebSearchBinding.Match? { WebSearchBinding.find(in: integrations.enabledTools) }

    var tools: [RegisteredTool] {
        var list: [RegisteredTool] = []
        if searchMatch != nil {
            list.append(RegisteredTool(
                id: "builtin/\(WebSearchBinding.name)", source: .builtIn, name: WebSearchBinding.name,
                title: "Search the web", description: WebSearchBinding.description,
                schema: WebSearchBinding.schema, needsApproval: false,
                enabled: isBuiltInEnabled(WebSearchBinding.name)))
        }
        for tool in listedBuiltIns {
            list.append(RegisteredTool(
                id: "builtin/\(tool.name)", source: .builtIn, name: tool.name, title: tool.title,
                description: tool.description, schema: tool.schema, needsApproval: false,
                enabled: isBuiltInEnabled(tool.name)))
        }
        for source in publicSources {
            guard let server = source.server else { continue }
            for pin in source.tools {
                list.append(RegisteredTool(
                    id: IntegrationsLogic.toolKey(serverID: server.id, toolName: pin.name),
                    source: .mcp(serverID: server.id, serverName: server.name),
                    name: pin.name, title: pin.title, description: pin.summary,
                    schema: pin.schema, needsApproval: false,
                    enabled: integrations.isEnabled(pin.mcpTool, on: server)))
            }
        }
        for server in integrations.servers {
            let state = integrations.state(for: server)
            guard state.status == .connected else { continue }
            for tool in state.tools {
                list.append(RegisteredTool(
                    id: IntegrationsLogic.toolKey(serverID: server.id, toolName: tool.name),
                    source: .mcp(serverID: server.id, serverName: server.name),
                    name: tool.name, title: tool.displayName, description: tool.description ?? tool.displayName,
                    schema: JSONSchema(tool.inputSchema),
                    needsApproval: !server.skipsApproval(tool),
                    enabled: integrations.isEnabled(tool, on: server)))
            }
        }
        return list
    }

    func canPreSearch(modelSource: ModelSource) -> Bool {
        let exa = ToolSourceCatalog.exa
        guard let source = publicSources.first(where: { $0.id == exa.id }), let server = source.server,
            let search = source.tools.first(where: { $0.queryArgument == "query" })
        else { return false }
        return isOn(source, modelSource: modelSource) && integrations.isEnabled(search.mcpTool, on: server)
    }

    /// Runs Exa's search for `query` through the same host as a model's own call: the first-use note, the address and
    /// long-passage checks and the result cap all apply. Nil when search is off or cannot run.
    func preSearch(query: String, approver: any ToolApproving, context: ToolContext) async -> ToolResult? {
        guard let model = context.modelSource, canPreSearch(modelSource: model) else { return nil }
        var searchContext = context
        searchContext.modelSource = nil
        searchContext.forcedSourceIDs = [ToolSourceCatalog.exa.id]
        searchContext.onlyForced = true
        guard let host = makeHost(approver: approver, context: searchContext) else { return nil }
        let arguments = JSONValue.object(["query": .string(query)]).jsonString()
        return await host.execute(ToolCall(id: UUID().uuidString, name: "web_search_exa", argumentsJSON: arguments))
    }

    private struct HostPlan {
        var match: WebSearchBinding.Match?
        var scrape: WebSearchBinding.Match?
        var builtIns: [any BuiltInTool]
        var mcpTools: [(server: MCPServer, tool: MCPTool)]

        /// Search, page reading and every MCP tool need the connection.
        var usesNetwork: Bool { match != nil || scrape != nil || !mcpTools.isEmpty || builtIns.contains { $0.needsNetwork } }
    }

    private var connectedTools: [(server: MCPServer, tool: MCPTool)] {
        integrations.servers.flatMap { server -> [(server: MCPServer, tool: MCPTool)] in
            let state = integrations.state(for: server)
            return state.status == .connected ? state.tools.map { (server: server, tool: $0) } : []
        }
    }

    /// Every tool of the connected servers and the public services, also those that are off in Settings.
    private var reachableMCPTools: [(server: MCPServer, tool: MCPTool)] {
        var list = connectedTools
        for source in publicSources {
            if let server = source.server { list += source.tools.map { (server: server, tool: $0.mcpTool) } }
        }
        return list
    }

    /// Which of the tools that the user chose for an agent cannot be offered. Waits up to `limit` for the tool servers when one
    /// is missing. With nil the agent has what a chat has: that waits too, and misses nothing by name.
    func missingTools(of chosen: [String]?, within limit: Duration) async -> [String] {
        if let chosen, unknown(in: chosen).isEmpty { return [] }
        if limit > .zero { await integrations.connect(within: limit) }
        return unknown(in: chosen ?? [])
    }

    /// Connects those of `sources` that are servers of the user and not connected, for at most 10 seconds. Nil when there is none.
    func connect(_ sources: Set<String>) -> Task<Void, Never>? {
        let servers = integrations.servers.filter { sources.contains($0.id) && integrations.state(for: $0).status != .connected }
        guard !servers.isEmpty else { return nil }
        return Task { await integrations.connect(servers, within: .seconds(10)) }
    }

    private func unknown(in names: [String]) -> [String] {
        let reachable = reachableMCPTools
        var known = Set(listedBuiltIns.map(\.name) + reachable.map(\.tool.name))
        if decisions != nil { known.insert(DecideTool.toolName) }
        if WebSearchBinding.find(in: reachable) != nil { known.insert(WebSearchBinding.name) }
        return names.filter { !known.contains($0) }
    }

    private func plan(for context: ToolContext) -> HostPlan {
        let situation = toolSituation(for: context.modelSource)
        let forced = context.forcedSourceIDs, only = context.narrowsToForced
        let chosen = only ? nil : context.toolNames.map(Set.init)
        func isOffered(_ name: String) -> Bool { chosen.map { $0.contains(name) } ?? isBuiltInEnabled(name) }
        let deviceOn = chosen != nil || isOn(ToolSourceCatalog.device, in: situation, forced: forced, only: only)
        let available = chosen == nil ? activeMCPTools(situation, forced: forced, only: only) : reachableMCPTools
        var mcpTools = available
        if let chosen {
            mcpTools.removeAll { server, tool in
                let isNamed = forced.contains(source(for: server).id) && integrations.isEnabled(tool, on: server)
                return !chosen.contains(tool.name) && !isNamed
            }
        }
        let match = isOffered(WebSearchBinding.name) ? WebSearchBinding.find(in: available) : nil
        let scrape = deviceOn && isOffered(FetchURLTool.toolName) ? WebSearchBinding.findScrape(in: available) : nil
        if let match {
            // The model sees `web_search`, not the tool behind it twice.
            mcpTools.removeAll { $0.server.id == match.server.id && $0.tool.name == match.tool.name }
        }
        if let scrape {
            mcpTools.removeAll { $0.server.id == scrape.server.id && $0.tool.name == scrape.tool.name }
        }
        var builtIns = deviceOn ? self.builtIns.filter { isOffered($0.name) } : []
        if deviceOn, !context.attachments.isEmpty || context.listsFileTools, isOffered("read_attachment") {
            builtIns.append(ReadAttachmentTool(provider: ThreadAttachments(attachments: context.attachments)))
        }
        // Ranks with the rest in a four-tool window: Apple and local models already get each photo's text in the message.
        let images = context.attachments.filter { $0.kind == .image }
        if deviceOn, !images.isEmpty || context.listsFileTools, isOffered(OCRImageTool.toolName) {
            builtIns.append(OCRImageTool(images: images, store: attachmentStore, reader: imageReader))
        }
        builtIns = builtIns.map { [folders, botID = context.botID] tool in
            (tool as? any FolderTool)?.working { try botID.map(folders.bot) ?? folders.chats() } ?? tool
        }
        // Memory is not a plugin the user switches on here: the chat adds its tools when memory is on for it.
        if !only { builtIns += context.memoryTools }
        // `decide` has its own switch under Tools > AnyRouter; outside a cloud chat it asks before the text leaves.
        if !only, isOffered(DecideTool.toolName), let decisions {
            builtIns.append(DecideTool(service: decisions, onDevice: context.modelSource != .anyrouter))
        }
        return HostPlan(match: match, scrape: scrape, builtIns: builtIns, mcpTools: mcpTools)
    }

    func skipsOffline(_ context: ToolContext) -> Bool {
        context.isOffline && self.plan(for: context).usesNetwork
    }

    /// The tools for one chat request, or nil when none is on. Offline, the web tools stay listed and answer that they are
    /// not available, so the list a model reads does not follow the connection (agent v2 U7).
    func makeHost(approver: any ToolApproving, context: ToolContext = ToolContext()) -> AgentToolHost? {
        let plan = self.plan(for: context)
        let (match, scrape, builtIns, mcpTools) = (plan.match, plan.scrape, plan.builtIns, plan.mcpTools)
        guard match != nil || !builtIns.isEmpty || !mcpTools.isEmpty else { return nil }

        let reserved = AgentToolHost.reservedNames(builtIns: builtIns, hasSearch: match != nil)
        let mcpHost = mcpTools.isEmpty ? nil : integrations.makeToolHost(enabled: mcpTools, approver: approver, reserved: reserved)
        let search = match.map { (match: $0, client: integrations.client(for: $0.server)) }
        let fetch = scrape.map { (match: $0, client: integrations.client(for: $0.server)) }
        var offline: Set<String> = []
        if context.isOffline {
            offline = Set(builtIns.filter { $0.needsNetwork }.map { $0.name } + (mcpHost?.specs.map(\.name) ?? []))
            if match != nil { offline.insert(WebSearchBinding.name) }
        }
        return AgentToolHost(
            builtIns: builtIns, search: search, mcp: mcpHost, fetch: fetch, unavailable: offline,
            approver: approver, permissions: permissions,
            exfiltration: ExfiltrationGuard(userTexts: context.userTexts, offeredTexts: context.offeredTexts, knowledge: context.knowledge),
            profile: ToolProfile.forModel(context.modelSource, contextLength: context.contextLength), pick: context.toolPick)
    }
}
