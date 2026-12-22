import Foundation

/// What a task of a channel gives the agent that does it (`ChatAgent`). It is read once, when the reply starts, and stays with
/// the question.
@MainActor
struct ChannelWork {
    let store: AgentStore
    let usesOwnMemory: Bool
    private let requestID: String
    private let ownerID: String
    private let isAnswer: Bool
    private let askedByID: String?
    private let instruction: String
    private let isCloud: Bool

    /// Values, because the channel can be deleted while the reply is written.
    init(store: AgentStore, task: ChannelTaskRecord) {
        self.store = store
        (usesOwnMemory, isAnswer) = (task.usesOwnMemory, task.isAnswer)
        (requestID, ownerID, askedByID, instruction) = (task.requestID, task.ownerID, task.askedByID, task.instruction)
        isCloud = store.chat(ofTask: task.id)?.modelID.flatMap(AgentRunnerLogic.source) == .anyrouter
    }

    /// The user's messages that the agent may read. What a bot wrote is never here, also when the user sent it as a choice, so
    /// an address in it asks first.
    var userTexts: [String] {
        guard let (_, question, member) = place else { return [] }
        return ([question] + store.messages(besides: question, for: member))
            .filter { $0.role == .user && $0.origin != MessageRecord.choiceOrigin }.map(\.content)
    }

    /// The limits of a request are looked at between its steps, and one task can ask a cloud model several times. The round that
    /// uses up what is left is the last one with tools.
    var stops: [StopCondition] {
        guard let request = store.request(requestID), let channel = store.channel(request.channelID), isCloud else { return [] }
        let money = channel.setup.moneyLimitUSD - request.costUSD
        return [
            .tokenBudget(max(0, ChannelLimits.cloudTokens - request.cloudTokens)),
            StopCondition { progress in
                guard let cost = progress.usage?.costUSD, cost > 0, NSDecimalNumber(decimal: cost).doubleValue >= money else { return nil }
                return progress.round + 1
            },
        ]
    }

    /// Goes in front of the user's message.
    func note(for model: ModelDescriptor) -> String? {
        guard let (channel, question, member) = place else { return nil }
        let room = ChannelRoom.forModel(model)
        let earlier = ChannelPromptLogic.earlier(store.lines(store.messages(besides: question, for: member)), room: room)
        let setting = ChannelPromptLogic.Place(channel: channel.name, topic: channel.topic)
        if isAnswer {
            return ChannelPromptLogic.answerNote(setting, results: store.results(of: requestID), earlier: earlier, room: room)
        }
        return ChannelPromptLogic.partNote(
            setting, askedBy: askedByID.map(store.botName), instruction: instruction, earlier: earlier)
    }

    private var place: (channel: ChannelRecord, question: MessageRecord, member: ChannelMember)? {
        guard let request = store.request(requestID), let channel = store.channel(request.channelID),
            let question = store.message(request.questionID), let member = channel.setup.members[ownerID]
        else { return nil }
        return (channel, question, member)
    }
}

/// The tools that only read, for an agent whose tools the user did not choose.
struct ReadOnlyToolHost: ToolHost {
    let base: any ToolHost

    var specs: [ToolSpec] { base.specs.filter(\.isReadOnly) }

    func execute(_ call: ToolCall) async -> ToolResult {
        guard specs.contains(where: { $0.name == call.name }) else {
            return ToolResult(callID: call.id, name: call.name, text: "Unknown tool: \(call.name).", isError: true)
        }
        return await base.execute(call)
    }

    func sourceID(forTool name: String) -> String? { base.sourceID(forTool: name) }
}

/// Puts the channel and the bot that gave out the task on a request, and ends the asking after a few cards: a user who is asked
/// again and again allows without reading.
struct ChannelApprover: ToolApproving {
    let base: any ToolApproving
    /// Nil when the user is not asked any more.
    let asking: @MainActor @Sendable () -> ChannelAsker?
    let answered: @MainActor @Sendable () -> Void

    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        guard let asker = await asking() else { return .deny }
        var named = request
        named.asker = asker
        // A yes in a channel is for one call.
        named.canRemember = false
        let decision = await base.decide(named)
        await answered()
        return decision == .deny ? .deny : .allowOnce
    }
}
