import Foundation
import Testing
@testable import AnyRouter

/// A model that plays one scripted round per request and keeps what each request carried.
private final class ScriptedStep: ChatModel, @unchecked Sendable {
    let descriptor = testModel()
    let traits: ModelTraits
    private let lock = NSLock()
    private var scripts: [[ModelPart]]
    private var asked: [(rounds: [AgentRound], toolsOn: Bool)] = []
    private var system: [String?] = []
    private var ids: [UUID?] = []

    init(_ scripts: [[ModelPart]], budget: ContextBudget? = nil, rounds: Int = 0) {
        self.scripts = scripts
        traits = ModelTraits(budget: budget, maxToolRounds: rounds)
    }

    var requests: [(rounds: [AgentRound], toolsOn: Bool)] { lock.withLock { asked } }
    var systemPrompts: [String?] { lock.withLock { system } }
    var sessionIDs: [UUID?] { lock.withLock { ids } }

    /// Only result text counts, one token a character, so the budget tests can do the sums.
    func tokens(_ rounds: [AgentRound]) -> Int {
        rounds.flatMap(\.results).reduce(0) { $0 + $1.text.count }
    }

    func countTokens(_ request: ModelRequest) -> Int { tokens(request.runRounds) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let rounds = request.runRounds
        let toolsOn = request.toolsOn
        let events = lock.withLock { () -> [ModelPart] in
            asked.append((rounds, toolsOn))
            system.append(request.prompt.system)
            ids.append(request.sessionID)
            return scripts.count > 1 ? scripts.removeFirst() : scripts.first ?? []
        }
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

private struct Failing: Error, Equatable {}

/// A model whose request fails.
private struct BrokenStep: ChatModel {
    let descriptor = testModel()
    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { $0.finish(throwing: Failing()) }
    }
}

/// Answers `boom` with an error, `slow` after a long wait, `page` with `pageLength` characters, anything else with its arguments.
private final class LoopHost: ToolHost, @unchecked Sendable {
    let specs = ["look", "boom", "page"].map { ToolSpec(name: $0, title: nil, description: "", schema: "{}", isReadOnly: true) }
    var pageLength = 6_000
    let started = Flag()
    private let lock = NSLock()
    private var ran: [ToolCall] = []

    var calls: [ToolCall] { lock.withLock { ran } }

    func execute(_ call: ToolCall) async -> ToolResult {
        lock.withLock { ran.append(call) }
        switch call.name {
        case "boom": return ToolResult(callID: call.id, name: call.name, text: "boom failed", isError: true)
        case "slow":
            started.value = true
            try? await Task.sleep(for: .seconds(30))
            return ToolResult(callID: call.id, name: call.name, text: "The tool call was cancelled.", isError: true)
        case "page": return ToolResult(callID: call.id, name: call.name, text: String(repeating: "x", count: pageLength), isError: false)
        default: return ToolResult(callID: call.id, name: call.name, text: "saw \(call.argumentsJSON)", isError: false)
        }
    }
}

/// Keeps what each run handed back when it ended.
private final class EndHost: ToolHost, @unchecked Sendable {
    let specs = [ToolSpec(name: "look", title: nil, description: "", schema: "{}", isReadOnly: true)]
    private let lock = NSLock()
    private var kept: [[AgentRound]] = []

    var ended: [[AgentRound]] { lock.withLock { kept } }

    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "saw \(call.argumentsJSON)", isError: false)
    }

    func runEnded(sending rounds: [AgentRound]) async { lock.withLock { kept.append(rounds) } }
}

private func call(_ id: String, _ name: String = "look", _ arguments: String = "{}") -> ToolCall {
    ToolCall(id: id, name: name, argumentsJSON: arguments)
}

/// Rounds that each ask for a different page, so no call repeats (agent v2 U21); the last one plays from then on.
private func pages(_ count: Int = 5) -> [[ModelPart]] {
    (1...count).map { [.toolCall(call("p\($0)", "page", #"{"page":\#($0)}"#)), .finish(reason: "tool_calls")] }
}

/// Rounds that each make a different `look` call, so no call repeats (agent v2 U21); the last one plays from then on.
private func looks(_ count: Int) -> [[ModelPart]] {
    (1...count).map { [.toolCall(call("c\($0)", "look", #"{"n":\#($0)}"#)), .finish(reason: "tool_calls")] }
}

private func collect(_ stream: AsyncThrowingStream<ModelPart, Error>) async -> (deltas: [ModelPart], error: Error?) {
    var deltas: [ModelPart] = []
    do {
        for try await delta in stream { deltas.append(delta) }
        return (deltas, nil)
    } catch {
        return (deltas, error)
    }
}

struct AgentTests {
    @Test func aRoundStreamsAsItComesAndTheTailSumsEveryRound() async {
        let first = ResponseMetadata(provider: "one", promptTokens: 10)
        let second = ResponseMetadata(provider: "two", promptTokens: 5)
        let step = ScriptedStep([
            [.reasoning("hmm"), .text("Let me look. "), .toolCall(call("c1")), .usage(Usage(input: 10, output: 2)), .metadata(first),
             .finish(reason: "tool_calls")],
            [.text("Done."), .usage(Usage(input: 5, output: 1)), .metadata(second), .finish(reason: "stop")],
        ])
        let host = LoopHost()
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run())
        #expect(run.error == nil)
        let result = ToolResult(callID: "c1", name: "look", text: "saw {}", isError: false)
        #expect(run.deltas == [
            .reasoning("hmm"), .text("Let me look. "), .toolCall(call("c1")), .toolResult(result), .text("Done."),
            .metadata(ResponseMetadata.combining(first, second)!), .usage(Usage(input: 15, output: 3)), .finish(reason: "stop"),
        ])
        #expect(step.requests.map(\.toolsOn) == [true, true])
        #expect(step.requests[1].rounds == [AgentRound(text: "Let me look. ", calls: [call("c1")], results: [result])])
    }

    /// Agent v2 U5b: the host gets the rounds the last request sent and the answer, so the next turn sends the same bytes.
    @Test func aRunHandsItsHostTheRoundsItSentAndTheAnswer() async {
        let step = ScriptedStep([
            [.text("Let me look. "), .toolCall(call("c1")), .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let host = EndHost()
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run())
        let result = ToolResult(callID: "c1", name: "look", text: "saw {}", isError: false)
        #expect(host.ended == [[
            AgentRound(text: "Let me look. ", calls: [call("c1")], results: [result]), AgentRound(text: "Done.", calls: [], results: []),
        ]])
        let plain = EndHost()
        _ = await collect(Agent(model: ScriptedStep([[.text("Hi."), .finish(reason: "stop")]]), prompt: ModelPrompt(messages: []), host: plain, stops: [.steps(4), .repeatedCall]).run())
        #expect(plain.ended.isEmpty, "a reply without a tool round has nothing to send again")
    }

    /// A reply sent with its run is parts in the order the run wrote them, and reads back as the same rounds.
    @Test func aReplySentWithItsRunReadsBackAsItsRounds() {
        let first = AgentRound(
            text: "Let me look. ", calls: [call("c1")], results: [ToolResult(callID: "c1", name: "look", text: "a", isError: false)])
        let second = AgentRound(
            text: "", calls: [call("c2"), call("c3")],
            results: [ToolResult(callID: "c2", name: "look", text: "b", isError: false), ToolResult(callID: "c3", name: "look", text: "c", isError: true)])
        let answer = AgentRound(text: "Done.", calls: [], results: [])
        let message = ModelMessage(id: UUID(), replaying: [first, second, answer], attachments: [sampleAttachment()], createdAt: Date())
        #expect(message.role == .assistant && message.content == "Let me look. Done." && message.attachments.count == 1)
        #expect(message.toolRounds == [first, second, answer])
        #expect(ModelMessage(role: .assistant, content: "Done.").toolRounds == nil)
    }

    @Test func theRoundAfterTheLastToolRoundHasToolsOffAndItsCallsDoNotRun() async {
        let step = ScriptedStep(looks(2))
        let host = LoopHost()
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(2), .repeatedCall]).run())
        #expect(step.requests.map(\.toolsOn) == [true, true, false])
        #expect(host.calls.count == 2)
        #expect(run.deltas.last == .finish(reason: "tool_calls"))
    }

    @Test func withoutAHostNothingRunsAndToolsAreOff() async {
        let step = ScriptedStep([[.text("hi"), .toolCall(call("c")), .finish(reason: nil)]])
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: nil, stops: [.steps(8), .repeatedCall]).run())
        #expect(run.deltas == [.text("hi"), .finish(reason: nil)])
        #expect(step.requests.map(\.toolsOn) == [false])
    }

    @Test func theTextAModelWroteGoesBackInsteadOfTheTextShown() async {
        let step = ScriptedStep([
            [.text("Looking."), .wrote("Looking.<call>"), .toolCall(call("c")), .finish(reason: "stop")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: LoopHost(), stops: [.steps(4), .repeatedCall]).run())
        #expect(step.requests[1].rounds.first?.text == "Looking.<call>")
    }

    /// Agent design E5 with agent v2 U21: the error reaches the model and a failing call with other arguments still runs.
    /// The same call again, its keys in another order, does not run: it gets the earlier error with a note. A third time
    /// it gets no result, and the next round answers without tools.
    @Test func aRepeatedFailingCallGetsItsEarlierErrorThenTheRunAnswers() async {
        let step = ScriptedStep([
            [.toolCall(call("a", "boom", #"{"x":1,"y":"z"}"#)), .finish(reason: "tool_calls")],
            [.toolCall(call("b", "boom", #"{"x":2,"y":"z"}"#)), .finish(reason: "tool_calls")],
            [.toolCall(call("c", "boom", #"{ "y": "z", "x": 1 }"#)), .finish(reason: "tool_calls")],
            [.toolCall(call("d", "boom", #"{"y":"z","x":1}"#)), .finish(reason: "tool_calls")],
            [.text("It failed."), .finish(reason: "stop")],
        ])
        let host = LoopHost()
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(8), .repeatedCall]).run())
        #expect(host.calls.map(\.id) == ["a", "b"])
        #expect(step.requests.map(\.toolsOn) == [true, true, true, true, false])
        let last = step.requests[4].rounds
        #expect(last[0].results.first?.text == "boom failed", "the error text is in the next request")
        #expect(last[2].results == [ToolResult(callID: "c", name: "boom", text: "boom failed" + Agent.repeatedCallNote, isError: true)])
        #expect(last[3].results == [ToolResult(callID: "d", name: "boom", text: Agent.thirdCallText, isError: true)])
        #expect(run.deltas.filter { if case .toolCall = $0 { true } else { false } }.count == 2, "a repeat is not shown as run")
        #expect(run.deltas.last == .finish(reason: "stop"))
    }

    /// Agent v2 U14: the chat's id, set by the chat's middleware as the app does, is on every round of its run and on the
    /// turn an Apple run goes on as, since the middleware sits on the model the `Agent` calls.
    @Test func everyRoundCarriesTheSessionID() async {
        let chat = UUID()
        let step = ScriptedStep([
            [.toolCall(call("c1")), .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let inChat = step.using(CloudCacheMiddleware(sessionID: chat))
        _ = await collect(Agent(model: inChat, prompt: ModelPrompt(messages: []), host: LoopHost(), stops: [.steps(4), .repeatedCall]).run())
        #expect(step.sessionIDs == [chat, chat])
        let after = ScriptedStep([[.text("Sent."), .finish(reason: "stop")]])
        let agent = Agent(model: after.using(CloudCacheMiddleware(sessionID: chat)), prompt: ModelPrompt(messages: []), host: LoopHost())
        _ = await collect(agent.continuing(text: "", done: [], calls: []))
        #expect(after.sessionIDs == [chat])
        let outside = ScriptedStep([[.text("Hi."), .finish(reason: "stop")]])
        _ = await collect(Agent(model: outside, prompt: ModelPrompt(messages: []), host: nil).run())
        #expect(outside.sessionIDs == [nil])
    }

    /// Agent v2 U21: a call that worked, made again, gets its earlier result with a note instead of running twice; the
    /// third time stops the run, which answers with what it has.
    @Test func aRepeatedSuccessfulCallRunsOnceAndTheThirdStopsTheRun() async {
        let step = ScriptedStep([
            [.toolCall(call("a", "look", #"{"city":"Hue","days":2}"#)), .finish(reason: "tool_calls")],
            [.toolCall(call("b", "look", #"{"days":2,"city":"Hue"}"#)), .finish(reason: "tool_calls")],
            [.toolCall(call("c", "look", #"{"city":"Hue","days":2}"#)), .finish(reason: "tool_calls")],
            [.text("Two days in Hue."), .finish(reason: "stop")],
        ])
        let host = LoopHost()
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(8), .repeatedCall]).run())
        #expect(host.calls.map(\.id) == ["a"], "the tool runs once")
        #expect(step.requests.map(\.toolsOn) == [true, true, true, false])
        let last = step.requests[3].rounds.map(\.results)
        let first = #"saw {"city":"Hue","days":2}"#
        #expect(last[0] == [ToolResult(callID: "a", name: "look", text: first, isError: false)])
        #expect(last[1] == [ToolResult(callID: "b", name: "look", text: first + Agent.repeatedCallNote, isError: false)])
        #expect(last[2] == [ToolResult(callID: "c", name: "look", text: Agent.thirdCallText, isError: true)])
        #expect(run.deltas.contains(.text("Two days in Hue.")))
    }

    @Test func aFailedRequestEndsTheStreamWithItsError() async {
        let run = await collect(Agent(model: BrokenStep(), prompt: ModelPrompt(messages: []), host: LoopHost(), stops: [.steps(4), .repeatedCall]).run())
        #expect(run.error as? Failing == Failing())
        #expect(run.deltas.isEmpty)
    }

    @Test func stoppingDuringACallEndsTheRunWithoutAnotherRound() async throws {
        let step = ScriptedStep([[.toolCall(call("s", "slow")), .finish(reason: "tool_calls")]])
        let host = LoopHost()
        let consumer = Task { _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run()) }
        for _ in 0..<500 where !host.started.value { try await Task.sleep(for: .milliseconds(10)) }
        #expect(host.started.value)
        consumer.cancel()
        _ = await consumer.value
        #expect(step.requests.count == 1)
    }

    /// A device run cuts each new result to what is left and clears the oldest when the next round would not fit.
    @Test func aDeviceRunCutsNewResultsAndClearsOldOnes() async {
        let step = ScriptedStep(pages(), budget: ContextBudget(window: 4096, onDevice: true))
        let host = LoopHost()
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(5), .repeatedCall]).run())
        let budget = ContextBudget(window: 4096, onDevice: true)
        for request in step.requests {
            #expect(step.tokens(request.rounds) <= budget.limit)
        }
        let last = step.requests.last?.rounds.flatMap(\.results).map(\.text) ?? []
        #expect(last.count == 5)
        #expect(last.suffix(3).allSatisfy { $0.hasSuffix("[Cut to fit the model's window.]") })
        #expect(last.first?.hasPrefix("[Result cleared: page") == true)
    }

    /// A cloud run sends results whole and clears only when it frees at least 8,000 tokens (agent design 3.4).
    @Test func aCloudRunClearsOnlyInLargeSteps() async {
        let budget = ContextBudget(window: 20_000, onDevice: false)
        let step = ScriptedStep(pages(), budget: budget)
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: LoopHost(), stops: [.steps(5), .repeatedCall]).run())
        let cleared = step.requests.map { $0.rounds.flatMap(\.results).filter { $0.text.hasPrefix("[Result cleared") }.count }
        #expect(cleared == [0, 0, 0, 0, 0, 2], "four pages over the limit cannot free 8,000 tokens; five can")
        #expect(step.requests[4].rounds.flatMap(\.results).allSatisfy { $0.text.count == 6_000 }, "results are not cut")
    }
}

/// A host that keeps the rounds the loop announces before running them, and the calls it ran.
private final class RoundHost: ToolHost, @unchecked Sendable {
    let specs: [ToolSpec]
    init(sideEffect: ToolSideEffect = .read) {
        specs = [ToolSpec(name: "look", title: nil, description: "", schema: "{}", sideEffect: sideEffect)]
    }
    private let lock = NSLock()
    private var announced: [AgentSavedRound] = []
    private var ran: [String] = []

    var rounds: [AgentSavedRound] { lock.withLock { announced } }
    var calls: [String] { lock.withLock { ran } }

    func willRun(_ text: String, calls: [ToolCall]) async {
        lock.withLock { announced.append(AgentSavedRound(text: text, calls: calls)) }
    }

    func execute(_ call: ToolCall) async -> ToolResult {
        lock.withLock { ran.append(call.id) }
        return ToolResult(callID: call.id, name: call.name, text: "saw \(call.id)", isError: false)
    }
}

/// G4: a run that stopped for approval goes on from where it stopped (agent design 1.3).
struct AgentResumeTests {
    /// Both calls are announced before the first runs. Agent v2 U21: the two are the same read call, so it runs once and
    /// both get its result, the second with a note.
    @Test func everyRoundIsAnnouncedWithAllItsCallsAndTwoIdenticalReadsRunOnce() async {
        let step = ScriptedStep([
            [.text("Shown. "), .wrote("Shown. <call/>"), .toolCall(call("c1")), .toolCall(call("c2")), .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let host = RoundHost()
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run())
        #expect(host.rounds == [AgentSavedRound(text: "Shown. <call/>", calls: [call("c1"), call("c2")])], "the text the next request carries")
        #expect(host.calls == ["c1"], "the identical read runs once")
        #expect(step.requests[1].rounds.first?.results == [
            ToolResult(callID: "c1", name: "look", text: "saw c1", isError: false),
            ToolResult(callID: "c2", name: "look", text: "saw c1" + Agent.repeatedCallNote, isError: false),
        ])
    }

    /// A write is never answered from an earlier result (PLAN LA1): the same write twice runs twice, and asks each time.
    @Test func twoIdenticalWritesBothRun() async {
        let step = ScriptedStep([
            [.toolCall(call("c1")), .toolCall(call("c2")), .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let host = RoundHost(sideEffect: .write)
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run())
        #expect(host.calls == ["c1", "c2"])
    }

    @Test func aResumedRunGoesOnFromTheFirstCallWithoutAResult() async {
        let one = ToolResult(callID: "c1", name: "look", text: "one", isError: false)
        let two = ToolResult(callID: "c2", name: "look", text: "two", isError: false)
        let first = AgentRound(text: "Look first.", calls: [call("c1")], results: [one])
        let pending = AgentRound(text: "Now two more.", calls: [call("c2"), call("c3")], results: [two])
        let step = ScriptedStep([[.text("All done."), .finish(reason: "stop")]])
        let host = RoundHost()
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: [.steps(4), .repeatedCall]).run(resuming: AgentResume(rounds: [first], pending: pending)))
        #expect(host.calls == ["c3"], "c2 ran before the app closed")
        #expect(host.rounds.isEmpty, "the stopped round was saved before the app closed")
        let three = ToolResult(callID: "c3", name: "look", text: "saw c3", isError: false)
        #expect(run.deltas == [.toolCall(call("c3")), .toolResult(three), .text("All done."), .finish(reason: "stop")])
        #expect(step.requests.count == 1, "no model round before the waiting call runs")
        #expect(step.requests.first?.rounds == [first, AgentRound(text: pending.text, calls: pending.calls, results: [two, three])])
    }

    @Test func anAppleRunGoesOnAsANewTurnWithTheResultsAsText() async {
        let engine = ScriptedEngine(chunks: ["Sent."])
        let earlier = ToolResult(callID: "c0", name: "look", text: "zero", isError: false)
        let agent = Agent(
            model: engine.model(for: testModel()), prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "send it")]), host: RoundHost())
        let run = await collect(agent.continuing(text: "Sending.", done: [earlier], calls: [call("c1")]))
        let result = ToolResult(callID: "c1", name: "look", text: "saw c1", isError: false)
        #expect(run.deltas == [.toolCall(call("c1")), .toolResult(result), .text("Sent."), .finish(reason: "stop")])
        #expect(engine.messagesSeen.lastTexts == ["Your tool calls answered:\nlook: zero\nlook: saw c1\nGo on with your answer."])
    }
}

/// A host whose one tool is the demo's note.
private struct NoteHost: ToolHost {
    let specs = [ToolSpec(name: DemoSendNoteTool.toolName, title: nil, description: "", schema: "{}", isReadOnly: false)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "The note was sent.", isError: false)
    }
}

/// A host that repeats a line after the last result from round 3, as the chat's notes do.
private struct RecitingHost: ToolHost {
    let specs = [ToolSpec(name: "look", title: nil, description: "", schema: "{}", isReadOnly: true)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "saw", isError: false)
    }
    func recitation() async -> String? { "Your notes" }
}

/// A model that says nothing of itself.
private struct PlainModel: ChatModel {
    let descriptor = testModel()
    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Puts the round's number in its system text and keeps results as the host gave them.
private struct NumberingPreparer: StepPreparing {
    let request: ModelRequest
    func prepare(after rounds: [AgentRound], toolsOn: Bool) async -> (request: ModelRequest, rounds: [AgentRound]) {
        var numbered = request.carrying(rounds, toolChoice: toolsOn ? ToolChoice.auto : ToolChoice.none)
        numbered.prompt.system = "Round \(rounds.count + 1)."
        return (numbered, rounds)
    }
    func finished(_ round: AgentRound, sent: [AgentRound]) -> AgentRound { round }
}

private func done(_ id: String, _ text: String = "saw") -> ToolResult {
    ToolResult(callID: id, name: "look", text: text, isError: false)
}

/// Agent v2 K2a: the stop conditions replace each loop's own limits, and a run stops where it did before.
struct AgentStopTests {
    @Test func eachConditionGivesTheMostToolRounds() {
        #expect(StopCondition.steps(3).maxRounds(AgentProgress(round: 0)) == 3)
        let budget = StopCondition.tokenBudget(100)
        #expect(budget.maxRounds(AgentProgress(round: 0)) == nil)
        #expect(budget.maxRounds(AgentProgress(round: 1, usage: Usage(input: 60, output: 30))) == nil)
        #expect(budget.maxRounds(AgentProgress(round: 1, usage: Usage(input: 60, output: 40))) == 2, "the round that reaches it is the last with tools")
        #expect(StopCondition.repeatedCall.maxRounds(AgentProgress(round: 2)) == nil)
        #expect(StopCondition.repeatedCall.maxRounds(AgentProgress(round: 2, repeatedCall: true)) == 3)
    }

    @Test func withoutStopsTheModelsOwnLimitHolds() async {
        let step = ScriptedStep(looks(2), rounds: 2)
        let host = LoopHost()
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host).run())
        #expect(step.requests.map(\.toolsOn) == [true, true, false])
        #expect(host.calls.count == 2)
    }

    @Test func theRoundWhoseUsageReachesTheBudgetIsTheLastWithTools() async {
        let step = ScriptedStep([
            [.toolCall(call("a", "look", #"{"n":1}"#)), .usage(Usage(input: 50, output: 10)), .finish(reason: "tool_calls")],
            [.toolCall(call("b", "look", #"{"n":2}"#)), .usage(Usage(input: 30, output: 10)), .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let host = LoopHost()
        let stops: [StopCondition] = [.steps(8), .tokenBudget(100), .repeatedCall]
        _ = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: host, stops: stops).run())
        #expect(step.requests.map(\.toolsOn) == [true, true, false])
        #expect(host.calls.map(\.id) == ["a", "b"], "the calls of the round that reached it still run")
    }

    /// The demo approval model keeps its two rounds: the note, then what it returned.
    @Test func theDemoApprovalModelProposesTheNoteThenSaysWhatItReturned() async {
        let model = DemoApprovalModel(base: DemoModel(descriptor: testModel()))
        #expect(model.traits.maxToolRounds == 2)
        let run = await collect(Agent(model: model, prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "Send it")]), host: NoteHost()).run())
        let note = ToolCall(id: "demo-note", name: DemoSendNoteTool.toolName, argumentsJSON: "{}")
        let sent = ToolResult(callID: "demo-note", name: DemoSendNoteTool.toolName, text: "The note was sent.", isError: false)
        #expect(run.deltas == [.toolCall(note), .toolResult(sent), .text("Result: The note was sent."), .finish(reason: "stop")])
    }

    @Test func aResumedRunWithoutToolsEndsWithoutAskingTheModel() async {
        let step = ScriptedStep([[.text("Hi."), .finish(reason: "stop")]])
        let resume = AgentResume(rounds: [], pending: AgentRound(text: "", calls: [call("c")], results: []))
        let run = await collect(Agent(model: step, prompt: ModelPrompt(messages: []), host: nil).run(resuming: resume))
        #expect(run.deltas == [.finish(reason: nil)])
        #expect(step.requests.isEmpty)
    }

    @Test func aModelThatSaysNothingOfItselfTakesNoToolRoundsAndCountsNothing() {
        let model = PlainModel()
        #expect(model.traits.maxToolRounds == 0 && model.traits.budget == nil && !model.traits.runsTools && !model.traits.runsSubagents)
        #expect(model.countTokens(ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]))) == 0)
    }
}

/// Agent v2 K2a: `ChatStepPreparer` shapes each round the way the loop did: the rounds as replies after the question, the
/// recitation from round 3, tools off on the round that must answer, and a device model's results cut to what is left.
struct ChatStepPreparerTests {
    private let question = ModelMessage(role: .user, content: "Look twice.")

    private func make(budget: ContextBudget? = nil) -> ChatStepPreparer {
        let request = ModelRequest(prompt: ModelPrompt(messages: [question]), tools: RecitingHost().specs)
        return ChatStepPreparer(model: ScriptedStep([]), budget: budget, request: request, host: RecitingHost())
    }

    @Test func theRoundsGoAfterTheQuestionAsRepliesAndTheLastRoundAnswers() async {
        var preparer = make()
        let first = AgentRound(text: "Looking.", calls: [call("a")], results: [done("a")])
        let prepared = await preparer.prepare(after: [first], toolsOn: false)
        #expect(prepared.rounds == [first])
        #expect(prepared.request.toolChoice == ToolChoice.none)
        #expect(prepared.request.prompt.messages.first == question)
        #expect(prepared.request.prompt.messages.dropFirst().map(\.toolRounds) == [[first]], "one reply a round")
        #expect(prepared.request.runRounds == [first])
        let opening = await preparer.prepare(after: [], toolsOn: true)
        #expect(opening.request.toolChoice == .auto)
    }

    @Test func fromRoundThreeTheRecitationFollowsTheLastResultOfTheRequestOnly() async {
        var preparer = make()
        let rounds = [AgentRound(text: "", calls: [call("a")], results: [done("a")]), AgentRound(text: "", calls: [call("b")], results: [done("b")])]
        let second = await preparer.prepare(after: Array(rounds.prefix(1)), toolsOn: true)
        #expect(second.rounds == Array(rounds.prefix(1)), "round 2 recites nothing")
        let third = await preparer.prepare(after: rounds, toolsOn: true)
        #expect(third.rounds[0].results[0].text == "saw")
        #expect(third.rounds[1].results[0].text == "saw\n\nYour notes")
        #expect(rounds[1].results[0].text == "saw", "the run keeps the result as it was")
    }

    @Test func aDeviceRoundCutsItsResultsAndACloudRoundKeepsThem() {
        let page = String(repeating: "x", count: 6_000)
        let round = AgentRound(text: "", calls: [call("p", "page")], results: [done("p", page)])
        let device = make(budget: ContextBudget(window: 4096, onDevice: true)).finished(round, sent: [])
        #expect(device.results[0].text.hasSuffix("[Cut to fit the model's window.]"))
        #expect(make(budget: ContextBudget(window: 4096, onDevice: false)).finished(round, sent: []) == round)
        #expect(make().finished(round, sent: []) == round)
    }

    /// Agent v2 U20: when old results must go, error results go last, since they tell the model what not to try again.
    /// The request that clears more names the break, for the prefix probe; the next one, clearing no more, does not.
    @Test func anErrorResultSurvivesClearingAndTheClearingIsNamed() async {
        var preparer = make(budget: ContextBudget(window: 4096, onDevice: true))
        let failed = ToolResult(callID: "e", name: "look", text: "The site refused the request.", isError: true)
        let rounds = [
            AgentRound(text: "", calls: [call("e")], results: [failed]),
            AgentRound(text: "", calls: [call("p")], results: [done("p", String(repeating: "x", count: 3_500))]),
        ] + ["a", "b", "c"].map { AgentRound(text: "", calls: [call($0)], results: [done($0, String(repeating: "y", count: 100))]) }
        let cleared = await preparer.prepare(after: rounds, toolsOn: true)
        #expect(cleared.rounds[0].results[0] == failed, "the older error stays whole")
        #expect(RunBudgetLogic.isStub(cleared.rounds[1].results[0].text), "the page goes first")
        #expect(cleared.request.contextBreak == .clearedResults)
        let again = await preparer.prepare(after: rounds, toolsOn: true)
        #expect(again.request.contextBreak == nil, "the same results cleared again repeat the last request")
    }

    /// A run that still does not fit after clearing, with no chat before its question to fold, goes out as it is.
    @Test func aRunWithNothingToFoldIsSentAsItIs() async {
        var preparer = make(budget: ContextBudget(window: 4096, onDevice: true))
        let rounds = ["a", "b", "c"].map { AgentRound(text: "", calls: [call($0)], results: [done($0, String(repeating: "y", count: 2_000))]) }
        let prepared = await preparer.prepare(after: rounds, toolsOn: true)
        #expect(prepared.request.contextBreak == nil)
        #expect(prepared.request.prompt.messages.first == question)
        #expect(!preparer.compacted)
    }

    @Test func anAgentTakesAPreparerOfItsOwn() async {
        let step = ScriptedStep([[.toolCall(call("a")), .finish(reason: "tool_calls")], [.text("Done."), .finish(reason: "stop")]])
        let request = ModelRequest(prompt: ModelPrompt(messages: []), tools: LoopHost().specs)
        let agent = Agent(model: step, prompt: request.prompt, host: LoopHost(), stops: [.steps(4)], preparer: NumberingPreparer(request: request))
        _ = await collect(agent.run())
        #expect(step.systemPrompts == ["Round 1.", "Round 2."])
    }
}
