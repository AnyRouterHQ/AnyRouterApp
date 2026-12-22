import Foundation

/// What an agent adds to the replies of its chat, for a run and for a message the user types: what it remembers, its tools
/// and its limits. Its goal and instructions are the chat's own instructions (`AgentStore.openThread`).
@MainActor
struct ChatAgent {
    let store: AgentStore
    let id: String
    let setup: AgentConfig

    var toolNames: [String]? { setup.toolNames }
    /// The user's own words outside the chat: an address in them may be opened without asking.
    var userTexts: [String] { [setup.goal, setup.instructions] }
    var stops: [StopCondition] { [.steps(setup.maxToolRounds), .repeatedCall] }

    /// What the agent knows and could send out in a run that nobody watches. The agent's chat has no other memory in it.
    func knowledge(in thread: ThreadRecord?) -> AgentKnowledge {
        AgentKnowledge(
            notes: store.memory(for: id).map(\.text),
            passages: (thread?.messages ?? []).flatMap { $0.toolSteps.compactMap { $0.result?.text } })
    }

    /// The newest memory that fits the model, as notes in front of the question. Nil when the model reads the same notes
    /// with an earlier question already.
    func memoryBlock(for model: ModelDescriptor, besides earlier: [String]) -> String? {
        let items = store.memory(for: id).map(\.text)
        guard let block = AgentMemoryLogic.block(items, budget: PromptBudget.forModel(model).memoryHits) else { return nil }
        return earlier.contains { $0.contains(block) } ? nil : block
    }

    /// The chat's tools with the agent's memory tools. They stand beside a small model's few slots, not in them, and such a
    /// model gets only `remember`: what it knows is in front of its question.
    func host(
        over base: (any ToolHost)?, model: any ChatModel, reply: MessageRecord, approver: (any ToolApproving)?
    ) -> any ToolHost {
        let memory = AgentMemoryTools(store: store, agentID: id, reply: reply)
        let isSmall = ToolProfile.forModel(model.descriptor.source, contextLength: model.descriptor.contextLength).maxTools <= 4
        // With `knowledge` the guard only looks at what leaves the device, which nothing here does.
        let own = AgentToolHost(
            builtIns: isSmall ? [memory.tools[0]] : memory.tools, search: nil, mcp: nil, approver: approver,
            exfiltration: ExfiltrationGuard(userTexts: [], knowledge: { AgentKnowledge() }))
        // The app's loop counts rounds. A framework that runs its own loop is held to as many calls.
        let limit = model.traits.runsTools ? setup.maxToolRounds : nil
        return ChatAgentHost(base: base, own: own, limit: limit, calls: CallCount(reply.toolSteps.count(where: { $0.result != nil })))
    }
}

struct ChatAgentHost: ToolHost {
    let base: (any ToolHost)?
    let own: AgentToolHost
    /// The most calls that run, nil for no limit here.
    let limit: Int?
    let calls: CallCount

    private func isOwn(_ name: String) -> Bool { own.specs.contains { $0.name == name } }

    var specs: [ToolSpec] { (base?.specs ?? []).filter { !isOwn($0.name) } + own.specs }

    func execute(_ call: ToolCall) async -> ToolResult {
        if let limit, await calls.next() > limit {
            return ToolResult(callID: call.id, name: call.name, text: AgentRunOutcomeLogic.limitText, isError: true)
        }
        if isOwn(call.name) { return await own.execute(call) }
        if let base { return await base.execute(call) }
        return ToolResult(callID: call.id, name: call.name, text: "Unknown tool: \(call.name).", isError: true)
    }

    func sourceID(forTool name: String) -> String? { isOwn(name) ? own.sourceID(forTool: name) : base?.sourceID(forTool: name) }
}

actor CallCount {
    private var count: Int

    init(_ count: Int) { self.count = count }

    func next() -> Int {
        count += 1
        return count
    }
}
