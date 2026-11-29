import Foundation

/// One tool round of a run: what the model wrote, the calls it asked for, and the answer to each, in the same order.
struct AgentRound: Equatable, Sendable, Codable {
    /// The round's text as the model wrote it, with its calls when it writes them inline.
    var text: String
    var calls: [ToolCall]
    var results: [ToolResult]
}

extension ModelMessage {
    /// A reply sent again with the run that wrote it (agent v2 U5b): each round's text, calls and results, in order. The
    /// answer is the last round, the one without calls.
    init(id: UUID, replaying rounds: [AgentRound], attachments: [ChatAttachment] = [], createdAt: Date) {
        let parts = rounds.flatMap { round -> [Part] in
            let text: [Part] = round.text.isEmpty ? [] : [.text(round.text)]
            return text + round.calls.map(Part.toolCall) + round.results.map(Part.toolResult)
        }
        self.init(id: id, role: .assistant, parts: parts + attachments.map(Part.attachment), createdAt: createdAt)
    }

    /// The rounds of a reply sent with its run, for an engine to render its own way; nil for a message without calls.
    var toolRounds: [AgentRound]? {
        guard parts.contains(where: { if case .toolCall = $0 { true } else { false } }) else { return nil }
        var rounds: [AgentRound] = []
        var current = AgentRound(text: "", calls: [], results: [])
        for part in parts {
            switch part {
            case .text(let text):
                if !current.calls.isEmpty {
                    rounds.append(current)
                    current = AgentRound(text: "", calls: [], results: [])
                }
                current.text += text
            case .toolCall(let call):
                if !current.results.isEmpty {
                    rounds.append(current)
                    current = AgentRound(text: "", calls: [], results: [])
                }
                current.calls.append(call)
            case .toolResult(let result): current.results.append(result)
            case .attachment: break
            }
        }
        rounds.append(current)
        return rounds
    }
}

/// Where a run stopped, to go on from (agent design 1.3): the rounds that finished, and the round whose calls were
/// running. The loop starts at `act` with the first call of `pending` that has no result.
struct AgentResume: Equatable, Sendable {
    var rounds: [AgentRound]
    var pending: AgentRound
}

/// What a run has done, as its stop conditions read it.
struct AgentProgress: Sendable {
    /// Tool rounds done before the round that is being read.
    var round: Int
    /// The usage of every round so far.
    var usage: Usage? = nil
    /// A read call of the round was the third with its fingerprint, so it did not run (agent v2 U21).
    var repeatedCall = false
}

/// When a run stops calling tools (agent v2 K2a). Each condition gives the most tool rounds the run may take, or nil; the
/// run keeps the lowest it was given, and the round after the last tool round answers with tools off.
struct StopCondition: Sendable {
    let maxRounds: @Sendable (AgentProgress) -> Int?

    /// At most `n` tool rounds.
    static func steps(_ n: Int) -> StopCondition { StopCondition { _ in n } }

    /// The round whose usage reaches `tokens` is the last with tools: its calls still run, and the next round answers.
    static func tokenBudget(_ tokens: Int) -> StopCondition {
        StopCondition { progress in
            guard let usage = progress.usage, usage.input + usage.output >= tokens else { return nil }
            return progress.round + 1
        }
    }

    /// The round after a read call made a third time answers (agent design E5, agent v2 U21).
    static let repeatedCall = StopCondition { $0.repeatedCall ? $0.round + 1 : nil }
}

/// The app's one tool loop (PLAN D28, agent design 1.2 and 3.4, agent v2 K2a). It walks `AgentGraph`: asks the model for
/// one round at a time, runs the calls it proposes through the `ToolHost` inside a `ToolRunScope`, and calls no more
/// tools once a `StopCondition` says so. It streams text and reasoning as they come, `.toolCall` before each call runs
/// and `.toolResult` after it, then the metadata and the usage of all rounds, then `.finish`. A model that runs its
/// framework's own tool loop (`ModelTraits.runsTools`) gets the host as its executor and is asked once.
struct Agent: Sendable {
    /// What follows the earlier result when the model makes the same read call again (agent v2 U21). It does not run again.
    static let repeatedCallNote = "\n\n[You made this exact call before, so it was not run again. This is its earlier result.]"
    /// What the model reads when it makes the same read call a third time. It does not run, and the next round answers.
    static let thirdCallText = "This exact call was already made twice, so it was not run again. Answer with what you have."

    let model: any ChatModel
    let traits: ModelTraits
    /// The run's request without its rounds: the prompt, the host's tools and the settings.
    let request: ModelRequest
    let host: (any ToolHost)?
    let stops: [StopCondition]
    let preparer: any StepPreparing

    /// By default the model's own round limit and `repeatedCall` stop the run, and `ChatStepPreparer` shapes each round.
    init(
        model: any ChatModel, prompt: ModelPrompt, host: (any ToolHost)?, settings: GenerationParams = GenerationParams(),
        stops: [StopCondition]? = nil, preparer: (any StepPreparing)? = nil
    ) {
        let traits = model.traits
        let request = ModelRequest(prompt: prompt, tools: host?.specs ?? [], settings: settings, executor: traits.runsTools ? host : nil)
        self.model = model
        self.traits = traits
        self.request = request
        self.host = host
        self.stops = stops ?? [.steps(traits.maxToolRounds), .repeatedCall]
        // The answer's reserve is this request's most output tokens (agent v2 U18).
        let budget = traits.budget.map { ContextBudget(window: $0.window, onDevice: $0.onDevice, maxOutput: settings.maxTokens) }
        self.preparer = preparer ?? ChatStepPreparer(model: model, budget: budget, request: request, host: host)
    }

    /// With `resume` the run goes on from where it stopped, at `act`, instead of asking the model first. A model that runs
    /// its own tools saves no rounds to go on from; a stopped run of its goes on with `continuing`.
    func run(resuming resume: AgentResume? = nil) -> AsyncThrowingStream<ModelPart, Error> {
        if traits.runsTools { return model.stream(request) }
        let scope = ToolRunScope()
        return Self.stream({ emit in try await walk(resume: resume, scope: scope, emit: emit) }, onStop: { scope.cancelAll() })
    }

    /// A run that saved no rounds, such as one of Apple's whose framework loop cannot be entered again, goes on as a new
    /// turn (agent design 1.3, Apple row): the calls without a result run through the host, then the model is asked
    /// again with the earlier text and every result as text.
    func continuing(text: String, done: [ToolResult], calls: [ToolCall]) -> AsyncThrowingStream<ModelPart, Error> {
        Self.stream({ emit in
            var results = done
            if let host {
                for call in calls {
                    emit(.toolCall(call))
                    let result = await host.execute(call)
                    emit(.toolResult(result))
                    results.append(result)
                }
            }
            try Task.checkCancellation()
            var prompt = request.prompt
            if !text.isEmpty { prompt.messages.append(ModelMessage(role: .assistant, content: text)) }
            prompt.messages.append(ModelMessage(role: .user, content: Self.continuationText(results)))
            let turn = Agent(model: model, prompt: prompt, host: host, settings: request.settings, stops: stops)
            for try await part in turn.run() { emit(part) }
        }, onStop: {})
    }

    /// Runs `calls` at the same time and gives their results in the calls' order (agent v2 U24).
    private static func together(
        _ calls: [ToolCall], scope: ToolRunScope, host: any ToolHost, emit: @escaping @Sendable (ModelPart) -> Void
    ) async -> [ToolResult] {
        await withTaskGroup(of: (Int, ToolResult).self) { group in
            for (index, call) in calls.enumerated() {
                group.addTask { (index, await scope.run(call, host: host, emit: emit)) }
            }
            var results: [Int: ToolResult] = [:]
            for await (index, result) in group { results[index] = result }
            return calls.indices.compactMap { results[$0] }
        }
    }

    /// The tool results of a run that goes on as a new turn, as the user message of that turn.
    static func continuationText(_ results: [ToolResult]) -> String {
        let lines = results.map { "\($0.name): \(ToolRunScope.modelText(for: $0))" }
        return (["Your tool calls answered:"] + lines + ["Go on with your answer."]).joined(separator: "\n")
    }

    /// A stream fed by `body`. Stopping the consumer cancels it and calls `onStop`; a stop ends the stream without an error.
    private static func stream(
        _ body: @escaping @Sendable (_ emit: @escaping @Sendable (ModelPart) -> Void) async throws -> Void,
        onStop: @escaping @Sendable () -> Void
    ) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await body { _ = continuation.yield($0) }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                onStop()
            }
        }
    }

    private func walk(resume: AgentResume?, scope: ToolRunScope, emit: @escaping @Sendable (ModelPart) -> Void) async throws {
        var rounds = resume?.rounds ?? []
        var sent = rounds
        var proposed = resume?.pending ?? AgentRound(text: "", calls: [], results: [])
        var preparer = self.preparer
        var step = request
        var maxRounds = host == nil ? 0 : Int.max
        // Each read call's fingerprint, how many times the run made it and what it first answered (agent v2 U21).
        var seen: [String: (times: Int, result: ToolResult)] = [:]
        var usage: Usage?
        var metadata: ResponseMetadata?
        var finishReason: String?
        func limit(_ progress: AgentProgress) {
            for stop in stops { if let most = stop.maxRounds(progress) { maxRounds = min(maxRounds, most) } }
        }
        limit(AgentProgress(round: rounds.count))
        var node = resume == nil ? AgentNode.assemble : .act
        graph: while true {
            switch node {
            case .assemble:
                let prepared = await preparer.prepare(after: rounds, toolsOn: rounds.count < maxRounds)
                step = prepared.request
                sent = prepared.rounds
                node = AgentGraph.next(node, on: .fits, round: rounds.count, maxRounds: maxRounds)
            case .generate:
                proposed = AgentRound(text: "", calls: [], results: [])
                var wrote: String?
                for try await part in model.stream(step) {
                    switch part {
                    case .text(let piece):
                        proposed.text += piece
                        emit(part)
                    case .reasoning, .toolResult: emit(part)
                    case .wrote(let text): wrote = text
                    case .toolCall(let call): proposed.calls.append(call)
                    case .usage(let next): usage = usage.map { $0 + next } ?? next
                    case .metadata(let next): metadata = ResponseMetadata.combining(metadata, next)
                    case .finish(let reason): finishReason = reason
                    }
                }
                try Task.checkCancellation()
                if let wrote { proposed.text = wrote }
                limit(AgentProgress(round: rounds.count, usage: usage))
                node = AgentGraph.next(node, on: proposed.calls.isEmpty ? .noCalls : .calls, round: rounds.count, maxRounds: maxRounds)
                if node == .act { await host?.willRun(proposed.text, calls: proposed.calls) }
            case .act:
                guard let host else { break graph }
                var round = proposed
                var repeated = false
                // Read calls in a row run together; anything else, or a repeat, waits for them, and every result keeps its
                // call's place (agent v2 U24). Only read tools are answered from an earlier result (U21): a write or an
                // external call runs, and asks, every time.
                let reads = Set(host.specs.filter { $0.sideEffect == .read }.map(\.name))
                let cached = Set(host.specs.filter(\.isReadOnly).map(\.name))
                var batch: [ToolCall] = []
                func runBatch() async {
                    for (call, result) in zip(batch, await Self.together(batch, scope: scope, host: host, emit: emit)) {
                        seen[call.fingerprint] = (1, result)
                        round.results.append(result)
                    }
                    batch = []
                }
                // A resumed round already holds the results of the calls that ran before the app closed.
                for call in round.calls.dropFirst(round.results.count) {
                    try Task.checkCancellation()
                    let key = call.fingerprint
                    let dedupes = cached.contains(call.name)
                    if !reads.contains(call.name) || dedupes && (seen[key] != nil || batch.contains { $0.fingerprint == key }) {
                        await runBatch()
                    }
                    if dedupes, let earlier = seen[key] {
                        let again = earlier.times == 1
                        let text = again ? earlier.result.text + Self.repeatedCallNote : Self.thirdCallText
                        round.results.append(ToolResult(callID: call.id, name: call.name, text: text, isError: !again || earlier.result.isError))
                        repeated = repeated || !again
                        seen[key] = (earlier.times + 1, earlier.result)
                        continue
                    }
                    if reads.contains(call.name) {
                        batch.append(call)
                        continue
                    }
                    let result = await scope.run(call, host: host, emit: emit)
                    if dedupes { seen[key] = (1, result) }
                    round.results.append(result)
                }
                await runBatch()
                try Task.checkCancellation()
                limit(AgentProgress(round: rounds.count, usage: usage, repeatedCall: repeated))
                rounds.append(preparer.finished(round, sent: sent))
                node = AgentGraph.next(node, on: .resultsIn, round: rounds.count, maxRounds: maxRounds)
            default:
                // Compaction runs before the reply and approval inside the host, so the run never reaches these yet.
                break graph
            }
        }
        // What the last request sent, then the answer: the next turn sends the same bytes again (agent v2 U5b).
        if !rounds.isEmpty { await host?.runEnded(sending: sent + [AgentRound(text: proposed.text, calls: [], results: [])]) }
        if let metadata { emit(.metadata(metadata)) }
        if let usage { emit(.usage(usage)) }
        emit(.finish(reason: finishReason))
    }
}
