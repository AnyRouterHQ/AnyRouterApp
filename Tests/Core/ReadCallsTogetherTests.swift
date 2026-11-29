import Foundation
import Testing
@testable import AnyRouter

/// Two read tools that each hold until both have started, and a write that notes whether every read had finished.
private final class GatedHost: ToolHost, @unchecked Sendable {
    let specs = [
        ToolSpec(name: "read_a", title: nil, description: "", schema: "{}", sideEffect: .read),
        ToolSpec(name: "read_b", title: nil, description: "", schema: "{}", sideEffect: .read),
        ToolSpec(name: "write_c", title: nil, description: "", schema: "{}", sideEffect: .write),
    ]
    private let lock = NSLock()
    private var readsStarted = 0
    private var readsFinished = 0
    private var log: [String] = []

    var events: [String] { lock.withLock { log } }

    func execute(_ call: ToolCall) async -> ToolResult {
        guard call.name != "write_c" else {
            let afterReads = lock.withLock { () -> Bool in
                log.append("write")
                return readsFinished == 2
            }
            return ToolResult(callID: call.id, name: call.name, text: afterReads ? "written after both reads" : "written early", isError: false)
        }
        lock.withLock {
            readsStarted += 1
            log.append("start \(call.name)")
        }
        // The gate: a read answers only once the other has started too, or says it ran alone after two seconds.
        var together = false
        for _ in 0..<200 {
            if lock.withLock({ readsStarted >= 2 }) {
                together = true
                break
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        lock.withLock {
            readsFinished += 1
            log.append("end \(call.name)")
        }
        return ToolResult(callID: call.id, name: call.name, text: together ? "\(call.name) overlapped" : "\(call.name) alone", isError: false)
    }
}

/// One round with two reads and a write, then the answer.
private struct GatedModel: ChatModel {
    let descriptor = testModel()
    let traits = ModelTraits(maxToolRounds: 2)
    let calls: [ToolCall]

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let first = !request.prompt.messages.contains { $0.role == .assistant }
        let parts: [ModelPart] = first ? calls.map(ModelPart.toolCall) + [.finish(reason: "tool_calls")] : [.text("Done."), .finish(reason: "stop")]
        return AsyncThrowingStream { continuation in
            for part in parts { continuation.yield(part) }
            continuation.finish()
        }
    }
}

/// Agent v2 U24: the read calls of one round run at the same time; a write waits for them, and results keep their order.
struct ReadCallsTogetherTests {
    @Test func twoReadsOverlapAndTheWriteWaits() async throws {
        let calls = [
            ToolCall(id: "a", name: "read_a", argumentsJSON: "{}"),
            ToolCall(id: "b", name: "read_b", argumentsJSON: "{}"),
            ToolCall(id: "c", name: "write_c", argumentsJSON: "{}"),
        ]
        let host = GatedHost()
        var results: [ToolResult] = []
        let prompt = ModelPrompt(messages: [ModelMessage(role: .user, content: "Look and save.")])
        for try await part in Agent(model: GatedModel(calls: calls), prompt: prompt, host: host).run() {
            if case .toolResult(let result) = part { results.append(result) }
        }
        #expect(Set(results.map(\.text)) == ["read_a overlapped", "read_b overlapped", "written after both reads"])
        #expect(Array(host.events.prefix(2)).sorted() == ["start read_a", "start read_b"], "both reads start before either ends")
        #expect(host.events.last == "write")
        #expect(results.last?.callID == "c")
    }

    /// The model reads the results in the order it asked for them, whichever read finished first.
    @Test func theNextRoundGetsTheResultsInTheCallsOrder() async throws {
        let calls = [
            ToolCall(id: "b", name: "read_b", argumentsJSON: "{}"),
            ToolCall(id: "a", name: "read_a", argumentsJSON: "{}"),
        ]
        let model = RecordingGatedModel(calls: calls)
        for try await _ in Agent(model: model, prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "Look.")]), host: GatedHost()).run() {}
        let rounds = try #require(model.lastRequest?.prompt.messages.last?.toolRounds)
        #expect(rounds.flatMap(\.results).map(\.callID) == ["b", "a"])
    }
}

/// `GatedModel` that keeps the last request it got.
private final class RecordingGatedModel: ChatModel, @unchecked Sendable {
    let descriptor = testModel()
    let traits = ModelTraits(maxToolRounds: 2)
    private let base: GatedModel
    private let lock = NSLock()
    private var last: ModelRequest?

    init(calls: [ToolCall]) { base = GatedModel(calls: calls) }

    var lastRequest: ModelRequest? { lock.withLock { last } }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        lock.withLock { last = request }
        return base.stream(request)
    }
}
