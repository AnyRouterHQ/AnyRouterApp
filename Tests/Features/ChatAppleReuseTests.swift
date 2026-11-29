import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private final class SeenPrompts: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [ModelRequest] = []
    var all: [ModelRequest] { lock.withLock { raw } }
    func add(_ request: ModelRequest) { lock.withLock { raw.append(request) } }
}

private struct RecordingAppleEngine: ModelProvider {
    let source: ModelSource = .apple
    let seen: SeenPrompts

    func availableModels() async throws -> [ModelDescriptor] { [testModel()] }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        ScriptedModel(descriptor) { request in
            seen.add(request)
            return AsyncThrowingStream { continuation in
                continuation.yield(.text("Reply."))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
        }
    }
}

/// Agent v2 U15 through the app's own pipeline: the history a chat really sends (PromptAssembler, the stored replies) is
/// what the exact-match rule reads. The device test builds its history by hand, so this is what shows that reuse can
/// happen in the app at all.
@MainActor
struct ChatAppleReuseTests {
    private func chat(_ seen: SeenPrompts) async throws -> ChatViewModel {
        let registry = ModelRegistry()
        registry.register(RecordingAppleEngine(seen: seen))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        return ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
    }

    private func key(of request: ModelRequest, _ conversation: ApplePrompt.Conversation) throws -> AppleSessionKey {
        AppleSessionKey(sessionID: try #require(request.sessionID), instructions: conversation.instructions, tools: [])
    }

    @Test func aPlainSecondTurnGoesOnInTheSessionTheFirstKeptAndARegenerateStartsOver() async throws {
        let seen = SeenPrompts()
        let vm = try await chat(seen)
        vm.input = "Tell me about Lisbon"
        await vm.send()?.value
        vm.input = "And Porto?"
        await vm.send()?.value
        let requests = seen.all
        try #require(requests.count == 2)

        let first = try ApplePrompt.split(requests[0].prompt)
        let firstKey = try key(of: requests[0], first)
        let firstLedger = AppleSessionLedger(key: firstKey, after: first, answer: "Reply.", completed: true, toolCalls: 0)
        let second = try ApplePrompt.split(requests[1].prompt)
        let secondKey = try key(of: requests[1], second)
        let kept = try #require(firstLedger)
        #expect(
            AppleSessionPlan.make(kept: kept, key: secondKey, next: second) == .reuse,
            "the stored first reply and the first question are what the session read")

        let secondLedger = try #require(AppleSessionLedger(
            key: secondKey, after: second, answer: "Reply.", completed: true, toolCalls: 0))
        await vm.regenerate()?.value
        let last = try #require(seen.all.last)
        let regenerated = try ApplePrompt.split(last.prompt)
        let regeneratedKey = try key(of: last, regenerated)
        #expect(
            AppleSessionPlan.make(kept: secondLedger, key: regeneratedKey, next: regenerated) == .fresh,
            "the session already holds the reply being replaced")
    }
}
