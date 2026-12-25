import Foundation

/// What an agent adds to the replies of its chat, for a run and for a message the user types: what it remembers, its tools
/// and its limits. Its goal and instructions are the chat's own instructions (`AgentStore.openThread`).
@MainActor
struct ChatAgent {
    let store: AgentStore
    let id: String
    let setup: AgentConfig
    /// The task of a channel that is done in this chat. Nil in the agent's own chat.
    var work: ChannelWork?
    /// The task that is done in this chat (`AgentTaskRecord`). Nil in the agent's own chat.
    var taskID: String?

    var toolNames: [String]? { setup.toolNames }
    /// The user's own words outside the chat: an address in them may be opened without asking.
    var userTexts: [String] { [setup.goal, setup.instructions] + (work?.userTexts ?? []) }
    var stops: [StopCondition] {
        let most = setup.maxToolRounds
        // Saying how far a task is takes nothing from its work, up to a limit.
        let steps: [StopCondition] = taskID == nil
            ? [.steps(most)] : [.steps(most, besides: [AgentTaskLogic.updateName]), .steps(most + AgentTaskLogic.freeUpdates)]
        return steps + [.repeatedCall] + (work?.stops ?? [])
    }

    /// What it remembers for itself stays out of a channel, unless the user allowed it there.
    private var memory: [AgentMemoryItem] {
        let all = store.memory(for: id)
        guard let work, !work.usesOwnMemory else { return all }
        return all.filter { $0.scope == .user }
    }

    /// What the agent knows and could send out in a run that nobody watches. The agent's chat has no other memory in it.
    func knowledge(in thread: ThreadRecord?) -> AgentKnowledge {
        let messages = thread?.messages ?? []
        // In front of the questions stand results of others: of its tasks, or what the channel gave it.
        let passages = messages.flatMap { $0.toolSteps.compactMap { $0.result?.text } } + messages.compactMap(\.injectedContext)
        return AgentKnowledge(notes: memory.map(\.text), passages: passages)
    }

    /// The user started the task themself, on the Tasks screen. One that a reply of the bot started has that reply.
    var isUsersTask: Bool {
        guard let taskID, let task = store.agentTask(taskID) else { return false }
        return task.startedByMessageID == nil
    }

    /// The user's schedules, or what the bot planned for itself, which stands under a heading of its own.
    private func schedules(planned: Bool) -> String? {
        guard work == nil, taskID == nil else { return nil }
        let coming = store.schedules(for: id).filter {
            $0.isEnabled && !$0.isSpentFollowUp(at: store.clock()) && AgentFollowUpLogic.isFollowUp($0.id) == planned
        }
        let lines = coming.compactMap { schedule in
            schedule.rule.map { (AgentScheduleTextLogic.text($0, timeZoneID: schedule.timeZoneID), schedule.prompt) }
        }
        return AgentPromptLogic.schedules(
            lines, heading: planned ? AgentPromptLogic.followUpsHeading : AgentPromptLogic.schedulesHeading)
    }

    /// The newest memory that fits the model and the schedules, as notes in front of the question. Nil when the model reads
    /// the same notes with an earlier question already. How its tasks go always comes, because the newest state may be one that an
    /// earlier question had too. A run that nobody watches does not get it: it holds results that the run could send out. For
    /// work in a channel, what the channel says about it follows. A scheduled run is told to report only what matters, each time.
    func memoryBlock(
        for model: ModelDescriptor, besides earlier: [String], isRun: Bool, isScheduled: Bool = false, hasTools: Bool = false
    ) -> String? {
        let block = AgentMemoryLogic.block(memory.map(\.text), budget: PromptBudget.forModel(model).memoryHits)
        func new(_ note: String?) -> String? { note.flatMap { note in earlier.contains { $0.contains(note) } ? nil : note } }
        let tasks = work == nil && taskID == nil && !isRun ? store.taskNote(for: id) : nil
        let quiet = hasTools ? " " + AgentPromptLogic.nothingNewNote : ""
        let scheduled = isScheduled ? AgentPromptLogic.scheduledRunNote + quiet : nil
        return PromptAssembler.injectedContext(
            new(block), new(schedules(planned: false)), new(schedules(planned: true)), tasks, work?.note(for: model), scheduled)
    }

    /// The chat's tools with the agent's memory tools. They stand beside a small model's few slots, not in them, and such a
    /// model gets only `remember`: what it knows is in front of its question. In a channel nothing is saved to the agent's memory,
    /// and an agent whose tools the user did not choose only reads.
    /// `startsTasks` is true for a reply to words that the user sent by hand. A run or a task starts no task, so none can go on
    /// making more.
    func host(
        over base: (any ToolHost)?, model: any ChatModel, reply: MessageRecord, approver: (any ToolApproving)?, startsTasks: Bool = false,
        isScheduled: Bool = false
    ) -> any ToolHost {
        let memory = AgentMemoryTools(store: store, agentID: id, reply: reply)
        let isSmall = ToolProfile.forModel(model.descriptor.source, contextLength: model.descriptor.contextLength).maxTools <= 4
        var tools = isSmall ? [memory.tools[0]] : memory.tools
        if let work { tools = work.usesOwnMemory && !isSmall ? [memory.tools[1]] : [] }
        if let taskID {
            tools.append(UpdateTaskTool(store: store, taskID: taskID, replyID: reply.id))
        } else if work == nil, startsTasks, store.taskRunner != nil {
            tools.append(StartTaskTool(store: store, agentID: id, replyID: reply.id))
        }
        // In the bot's own chat, its tasks and its runs, never for a channel.
        if work == nil, store.agent(id)?.status == .active {
            tools.append(PlanFollowUpTool(store: store, agentID: id, replyID: reply.id))
        }
        // A reply that is written on after a relaunch has its run already.
        if work == nil, isScheduled || store.run(writing: reply.id)?.trigger == .schedule { tools.append(NothingNewTool()) }
        var base = base
        if work != nil, toolNames == nil, let all = base { base = ReadOnlyToolHost(base: all) }
        // With `knowledge` the guard only looks at what leaves the device, which nothing here does.
        let own = AgentToolHost(
            builtIns: tools, search: nil, mcp: nil, approver: approver,
            exfiltration: ExfiltrationGuard(userTexts: [], knowledge: { AgentKnowledge() }))
        // The app's loop counts rounds. A framework that runs its own loop is held to as many calls.
        let limit = model.traits.runsTools ? setup.maxToolRounds : nil
        let made = reply.toolSteps.filter { $0.result != nil }
        let updates = taskID == nil ? 0 : made.count(where: { $0.call.name == AgentTaskLogic.updateName })
        return ChatAgentHost(
            base: base, own: own, limit: limit, calls: CallCount(made.count - updates),
            updates: taskID == nil ? nil : CallCount(updates))
    }
}

struct ChatAgentHost: ToolHost {
    let base: (any ToolHost)?
    let own: AgentToolHost
    /// The most calls that run, nil for no limit here.
    let limit: Int?
    let calls: CallCount
    /// Counts what a task says about itself, which has a limit of its own. Nil outside a task.
    let updates: CallCount?

    private func isOwn(_ name: String) -> Bool { own.specs.contains { $0.name == name } }

    var specs: [ToolSpec] { (base?.specs ?? []).filter { !isOwn($0.name) } + own.specs }

    func execute(_ call: ToolCall) async -> ToolResult {
        if await isPastLimit(call) {
            return ToolResult(callID: call.id, name: call.name, text: AgentRunOutcomeLogic.limitText, isError: true)
        }
        if isOwn(call.name) { return await own.execute(call) }
        if let base { return await base.execute(call) }
        return ToolResult(callID: call.id, name: call.name, text: "Unknown tool: \(call.name).", isError: true)
    }

    private func isPastLimit(_ call: ToolCall) async -> Bool {
        guard let limit else { return false }
        if let updates, call.name == AgentTaskLogic.updateName { return await updates.next() > AgentTaskLogic.freeUpdates }
        return await calls.next() > limit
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
