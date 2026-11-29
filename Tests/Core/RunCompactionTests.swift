import Foundation
import Testing
@testable import AnyRouter

/// A cloud model with a 20,000-token window that counts every character it is sent as a token. It answers a summary
/// request with a short summary, asks for one call on each of its first three rounds, then answers.
private final class OverflowingModel: ChatModel, @unchecked Sendable {
    static let summary = "They planned a trip to Da Lat."
    let descriptor = testModel()
    let traits = ModelTraits(budget: ContextBudget(window: 20_000, onDevice: false), maxToolRounds: 3)
    private let lock = NSLock()
    private var log: [ModelRequest] = []

    var requests: [ModelRequest] { lock.withLock { log } }

    static func isSummary(_ request: ModelRequest) -> Bool {
        request.prompt.system == CompactionLogic.summarizerPrompt || request.prompt.system == CompactionLogic.structuredSummarizerPrompt
    }

    func countTokens(_ request: ModelRequest) -> Int {
        request.prompt.messages.flatMap(\.readTexts).reduce((request.prompt.system ?? "").count) { $0 + $1.count }
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let round = lock.withLock { () -> Int in
            log.append(request)
            return log.filter { !Self.isSummary($0) }.count
        }
        let parts: [ModelPart] = Self.isSummary(request)
            ? [.text(Self.summary), .finish(reason: "stop")]
            : round < 4
                ? [.toolCall(ToolCall(id: "c\(round)", name: "look", argumentsJSON: "{\"page\":\(round)}")), .finish(reason: "tool_calls")]
                : [.text("Done."), .finish(reason: "stop")]
        return AsyncThrowingStream { continuation in
            for part in parts { continuation.yield(part) }
            continuation.finish()
        }
    }
}

/// Answers every call with a 5,000-character page.
private struct PageHost: ToolHost {
    let specs = [ToolSpec(name: "look", title: nil, description: "", schema: "{}", isReadOnly: true)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: String(repeating: "r", count: 5_000), isError: false)
    }
}

/// Agent design E4, extended by agent v2 U20: a run whose rounds outgrow the window first clears old results, then
/// folds the chat before its question into one summary, once, and still answers.
struct RunCompactionTests {
    @Test func anOverflowingRunCompactsOnceAndFinishes() async throws {
        let model = OverflowingModel()
        let history = (0..<6).map { index in
            ModelMessage(role: index.isMultiple(of: 2) ? .user : .assistant, content: String(repeating: "h", count: 1_000))
        }
        let prompt = ModelPrompt(messages: history + [ModelMessage(role: .user, content: "Where next?")])
        var answer = ""
        for try await part in Agent(model: model, prompt: prompt, host: PageHost()).run() {
            if case .text(let piece) = part { answer += piece }
        }
        #expect(answer == "Done.")
        let summaries = model.requests.filter(OverflowingModel.isSummary)
        #expect(summaries.count == 1, "one summary for the run")
        let chat = model.requests.filter { !OverflowingModel.isSummary($0) }
        #expect(chat.count == 4)
        // Three pages and the chat outgrow the window on round 4. The newest three results are never cleared, so the run
        // folds the chat before the question instead.
        #expect(chat.map(\.contextBreak) == [nil, nil, nil, .compaction])
        let limit = ContextBudget(window: 20_000, onDevice: false).limit
        #expect(chat.allSatisfy { model.countTokens($0) <= limit })
        let folded = try #require(chat.last?.prompt.messages.first)
        #expect(folded.content.hasPrefix(PromptAssembler.summaryHeading))
        #expect(folded.content.contains(OverflowingModel.summary) && folded.content.hasSuffix("Where next?"))
        #expect(chat.last?.runRounds.count == 3, "the run's rounds stay")

        // The prefix probe takes the break from the request (agent v2 U5): planned, so allowed; unnamed, it is a break.
        let probed = try chat.map { request in
            var probe = try PrefixProbe.Request(localSystem: request.prompt.system, messages: request.prompt.messages)
            probe.planned = request.contextBreak.flatMap { PrefixProbe.PlannedBreak(rawValue: $0.rawValue) }
            return probe
        }
        #expect(PrefixProbe.breaks(probed).isEmpty)
        let unnamed = probed.map { request in
            var copy = request
            copy.planned = nil
            return copy
        }
        #expect(PrefixProbe.breaks(unnamed).count == 1)
    }
}
