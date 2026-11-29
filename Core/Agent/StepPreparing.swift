import Foundation

/// Shapes the request of each round of a run (agent v2 K2a).
protocol StepPreparing: Sendable {
    /// The request of the round after `rounds`, the run's finished tool rounds, and the rounds it carries. With `toolsOn`
    /// false the round must answer.
    mutating func prepare(after rounds: [AgentRound], toolsOn: Bool) async -> (request: ModelRequest, rounds: [AgentRound])
    /// A round once its calls ran, as the run keeps it. `sent` holds the rounds its request carried.
    func finished(_ round: AgentRound, sent: [AgentRound]) -> AgentRound
}

/// A chat's rounds (agent design 3.4 and 4): old results cleared to fit the window, error results last; when that is not
/// enough, the chat before the question folded into one summary, once a run (agent v2 U20); a device model's new results
/// cut to what is left, the host's recitation after the last result from round `recitesFromRound`, and tools off on the
/// round that must answer.
struct ChatStepPreparer: StepPreparing {
    /// The first round whose request repeats the host's recitation after its last tool result (agent design 4, "Todo
    /// recitation"). Shorter runs do not drift.
    static let recitesFromRound = 3

    let model: any ChatModel
    let budget: ContextBudget?
    /// The run's request without its rounds. A compaction inside the run replaces its messages.
    var request: ModelRequest
    let host: (any ToolHost)?
    /// The old results a cloud run stubbed in its last request.
    var stubbed = 0
    /// The results the last request sent as stubs, device and cloud, so a request that clears more says so.
    var stubsSent = 0
    /// The run folded its chat into a summary already: it does so once.
    var compacted = false

    mutating func prepare(after rounds: [AgentRound], toolsOn: Bool) async -> (request: ModelRequest, rounds: [AgentRound]) {
        let choice = toolsOn ? ToolChoice.auto : ToolChoice.none
        var sent = rounds
        var contextBreak: ContextBreak?
        if let budget {
            let (model, request) = (self.model, self.request)
            let kept = Self.cleared(rounds, stubbed: stubbed, budget: budget) { model.countTokens(request.carrying($0, toolChoice: choice)) }
            sent = kept.rounds
            stubbed = kept.stubbed
            let stubs = sent.flatMap(\.results).filter { RunBudgetLogic.isStub($0.text) }.count
            if stubs > stubsSent { contextBreak = .clearedResults }
            stubsSent = stubs
            if !compacted, model.countTokens(request.carrying(sent, toolChoice: choice)) > budget.limit,
               let folded = await Self.compacting(request, model: model, budget: budget) {
                self.request = folded
                compacted = true
                contextBreak = .compaction
            }
        }
        if rounds.count + 1 >= Self.recitesFromRound, let recitation = await host?.recitation() {
            sent = Self.recited(sent, recitation)
        }
        var next = request.carrying(sent, toolChoice: choice)
        next.contextBreak = contextBreak
        return (next, sent)
    }

    func finished(_ round: AgentRound, sent: [AgentRound]) -> AgentRound {
        guard let budget, budget.onDevice else { return round }
        // Each answer gets a share of what is left after this round's own text. The round is counted with its calls and
        // no results, which a model renders as the round's text alone.
        let asked = request.carrying(sent + [AgentRound(text: round.text, calls: round.calls, results: [])], toolChoice: .auto)
        let cap = RunBudgetLogic.resultCap(window: budget.window, left: budget.limit - model.countTokens(asked))
        var kept = round
        for index in kept.results.indices {
            kept.results[index].text = RunBudgetLogic.clip(kept.results[index].text, tokens: cap)
        }
        return kept
    }

    /// `request` with the chat before its question folded into one summary that `model` writes, so the run fits again
    /// after clearing could not make it (agent v2 U20). Nil when there is too little to fold or no summary came back.
    private static func compacting(_ request: ModelRequest, model: any ChatModel, budget: ContextBudget) async -> ModelRequest? {
        let messages = request.prompt.messages
        guard let question = messages.lastIndex(where: { $0.role == .user }),
              let plan = CompactionLogic.plan(messages: Array(messages[..<question]), compaction: nil, window: budget.window, keepRecent: 0),
              let summary = await CompactionLogic.summary(of: plan, by: model, structured: !budget.onDevice)
        else { return nil }
        let kept = messages.drop(while: { $0.id != plan.lastMessageID }).dropFirst()
        var folded = request
        folded.prompt.messages = PromptAssembler.assemble(instructions: nil, profile: nil, summary: summary, turns: Array(kept)).messages
        return folded
    }

    /// `rounds` with `recitation` after the last tool result. Only the request carries it; the stored result stays as it was.
    private static func recited(_ rounds: [AgentRound], _ recitation: String) -> [AgentRound] {
        var recited = rounds
        guard let round = recited.indices.last, let result = recited[round].results.indices.last else { return rounds }
        recited[round].results[result].text += "\n\n" + recitation
        return recited
    }

    /// The rounds as the next request carries them. A device run clears old results until they fit; a cloud run
    /// stubs more only in large steps, starting from the `stubbed` it sent last.
    private static func cleared(
        _ rounds: [AgentRound], stubbed: Int, budget: ContextBudget, tokens: ([AgentRound]) -> Int
    ) -> (rounds: [AgentRound], stubbed: Int) {
        let results = rounds.map { round in
            zip(round.calls, round.results).map {
                RunBudgetLogic.Result(name: $0.name, argumentsJSON: $0.argumentsJSON, text: $1.text, isError: $1.isError)
            }
        }
        func applying(_ texts: [[RunBudgetLogic.Result]]) -> [AgentRound] {
            zip(rounds, texts).map { round, texts in
                var round = round
                for (index, text) in texts.enumerated() { round.results[index].text = text.text }
                return round
            }
        }
        if budget.onDevice {
            return (applying(RunBudgetLogic.cleared(results) { tokens(applying($0)) <= budget.limit }), stubbed)
        }
        let count = RunBudgetLogic.cloudStubs(results, sent: stubbed, limit: budget.limit) { tokens(applying($0)) }
        return (applying(RunBudgetLogic.stubbing(results, oldest: count)), count)
    }
}

extension ModelRequest {
    /// This request with the run's `rounds` after its messages, each a reply sent with its run (agent v2 U5b), so a round
    /// goes out as the next turn sends it again. Each round is a message of its own, so a model counts its text apart.
    func carrying(_ rounds: [AgentRound], toolChoice: ToolChoice) -> ModelRequest {
        var next = self
        next.prompt.messages += rounds.map { ModelMessage(id: UUID(), replaying: [$0], createdAt: Date()) }
        next.toolChoice = toolChoice
        return next
    }
}
