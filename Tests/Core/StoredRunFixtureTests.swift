import Foundation
import Testing
@testable import AnyRouter

/// A model on the app's loop that answers once and keeps each request.
private final class AnsweringModel: ChatModel, @unchecked Sendable {
    let descriptor = testModel(id: "anyrouter/auto", source: .anyrouter)
    let traits = ModelTraits(maxToolRounds: 8)
    private let lock = NSLock()
    private var asked: [ModelRequest] = []

    var requests: [ModelRequest] { lock.withLock { asked } }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        lock.withLock { asked.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.text("Sent."))
            continuation.yield(.finish(reason: "stop"))
            continuation.finish()
        }
    }
}

/// Runs `send_email`, the call the saved run waits on.
private struct EmailHost: ToolHost {
    let specs = [ToolSpec(name: "send_email", title: nil, description: "", schema: "{}", sideEffect: .external)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "sent", isError: false)
    }
}

/// Agent v2 K1b: the message contract changes, and what is already saved on phones must still read. These fixtures are
/// the JSON the build before K1b writes: a reply's tool steps (with a subagent's child step, a cost and an approval) and a
/// run paused for approval. Every K1b wave keeps them green; a wave that has to change them breaks saved chats.
struct StoredRunFixtureTests {
    private let steps = #"""
    [{"call":{"id":"c1","name":"delegate","argumentsJSON":"{\"task\":\"find the docs\"}"},
    "result":{"callID":"c1","name":"delegate","text":"Actors run one call at a time.","isError":false,
    "costUSD":0.5,"promptTokens":300,"completionTokens":30},"sourceID":"device",
    "children":[{"call":{"id":"s1","name":"web_search","argumentsJSON":"{\"query\":\"swift actors\"}"},
    "result":{"callID":"s1","name":"web_search","text":"Actors isolate state.","isError":false}}],
    "approval":"allowOnce"},
    {"call":{"id":"c2","name":"send_email","argumentsJSON":"{}"},"sourceID":"device"}]
    """#

    private let pausedRun = #"""
    {"rounds":[{"text":"Let me send it. ","calls":[{"id":"c2","name":"send_email","argumentsJSON":"{}"}]}],
    "sideEffects":{"c2":"external"}}
    """#

    @Test func aReplysSavedToolStepsStillRead() {
        let record = MessageRecord(role: .assistant, content: "Actors run one call at a time.")
        record.toolTraceData = Data(steps.utf8)
        let read = record.toolSteps
        #expect(read.count == 2)
        #expect(read[0].call == ToolCall(id: "c1", name: "delegate", argumentsJSON: #"{"task":"find the docs"}"#))
        #expect(read[0].result?.costUSD == Decimal(0.5) && read[0].result?.promptTokens == 300)
        #expect(read[0].children?.first?.result?.text == "Actors isolate state.")
        #expect(read[0].approval == .allowOnce && read[0].sourceID == "device")
        #expect(read[1].result == nil, "the call that was waiting when the reply was saved")
    }

    @Test func aRunPausedForApprovalStillReads() {
        let run = AgentRunRecord(threadID: UUID(), messageID: UUID(), modelID: "anyrouter/auto")
        run.status = .awaitingApproval
        run.node = .approve
        run.stateData = Data(pausedRun.utf8)
        #expect(run.state == AgentRunState(
            rounds: [AgentSavedRound(text: "Let me send it. ", calls: [ToolCall(id: "c2", name: "send_email", argumentsJSON: "{}")])],
            sideEffects: ["c2": .external]))
        #expect(run.status == .awaitingApproval && run.node == .approve)
    }

    /// Agent v2 K2a: a run paused for approval before K2a goes on after it. Its saved state gives the resume, and the
    /// Agent starts at `act`: the waiting call runs before the model is asked anything.
    @Test func aRunPausedBeforeK2aGoesOnFromAct() async throws {
        let run = AgentRunRecord(threadID: UUID(), messageID: UUID(), modelID: "anyrouter/auto")
        run.stateData = Data(pausedRun.utf8)
        let record = MessageRecord(role: .assistant, content: "Let me send it. ")
        record.toolTraceData = Data(steps.utf8)
        let send = ToolCall(id: "c2", name: "send_email", argumentsJSON: "{}")
        let resume = try #require(AgentRunLogic.resume(run.state, steps: record.toolSteps))
        #expect(resume == AgentResume(rounds: [], pending: AgentRound(text: "Let me send it. ", calls: [send], results: [])))

        let model = AnsweringModel()
        let agent = Agent(model: model, prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "Send it")]), host: EmailHost())
        var parts: [ModelPart] = []
        for try await part in agent.run(resuming: resume) { parts.append(part) }
        let sent = ToolResult(callID: "c2", name: "send_email", text: "sent", isError: false)
        #expect(parts == [.toolCall(send), .toolResult(sent), .text("Sent."), .finish(reason: "stop")])
        #expect(model.requests.count == 1, "the model is asked once, after the call ran")
        #expect(model.requests.first?.runRounds == [AgentRound(text: "Let me send it. ", calls: [send], results: [sent])])
    }
}
