import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private final class PrewarmLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [UUID] = []
    var chats: [UUID] { lock.withLock { raw } }
    func add(_ chat: UUID) { lock.withLock { raw.append(chat) } }
}

/// A model of any source that records the chats it was asked to prewarm for.
private struct PrewarmingEngine: ModelProvider {
    let source: ModelSource
    let models: [ModelDescriptor]
    let log: PrewarmLog

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for descriptor: ModelDescriptor) -> any ChatModel { PrewarmingModel(descriptor: descriptor, log: log) }
}

private struct PrewarmingModel: ChatModel {
    let descriptor: ModelDescriptor
    let log: PrewarmLog

    func prewarm(chat: UUID) async { log.add(chat) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.text("Reply."))
            continuation.yield(.finish(reason: "stop"))
            continuation.finish()
        }
    }
}

/// Agent v2 U15: the composer's focus asks Apple's on-device model, and no other, to get ready for the chat's next turn.
@MainActor
struct ChatPrewarmTests {
    private let apple = testModel()
    private let pcc = testModel(id: ApplePCCLogic.modelID)
    private let gguf = testModel(id: "gguf/local", source: .gguf)
    private let mlx = testModel(id: "mlx/local", source: .mlx)
    private let cloud = testModel(id: "anyrouter/anthropic/claude", source: .anyrouter)

    private func chat(_ log: PrewarmLog) async throws -> ChatViewModel {
        let registry = ModelRegistry()
        registry.register(PrewarmingEngine(source: .apple, models: [apple, pcc], log: log))
        registry.register(PrewarmingEngine(source: .gguf, models: [gguf], log: log))
        registry.register(PrewarmingEngine(source: .mlx, models: [mlx], log: log))
        registry.register(PrewarmingEngine(source: .anyrouter, models: [cloud], log: log))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        return ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
    }

    private func focus(_ vm: ChatViewModel) async {
        await vm.composerFocused()?.value
    }

    @Test func focusOnAnOnDeviceAppleChatPrewarmsItOnceUntilAReplyHasUsedTheModel() async throws {
        let log = PrewarmLog()
        let vm = try await chat(log)
        vm.choose(apple)
        await focus(vm)
        await focus(vm)
        #expect(log.chats == [vm.draftThreadID], "once, for the id the first request of this chat will carry")
        vm.input = "Plan a week in Lisbon"
        await vm.send()?.value
        #expect(vm.thread?.id == vm.draftThreadID)
        await focus(vm)
        await focus(vm)
        #expect(log.chats == [vm.draftThreadID, vm.draftThreadID], "once more after the reply, for the session it kept")
    }

    @Test func noOtherModelIsPrewarmed() async throws {
        let log = PrewarmLog()
        let vm = try await chat(log)
        for model in [gguf, mlx, cloud, pcc] {
            vm.choose(model)
            #expect(vm.model == model, "the chat is on \(model.id)")
            await focus(vm)
        }
        #expect(log.chats.isEmpty)
    }

    @Test func switchingAwayAndBackPrewarmsAgain() async throws {
        let log = PrewarmLog()
        let vm = try await chat(log)
        vm.choose(apple)
        await focus(vm)
        vm.choose(cloud)
        await focus(vm)
        vm.choose(apple)
        await focus(vm)
        #expect(log.chats.count == 2)
    }

    @Test func theGateAsksOncePerChatAndAgainAfterAReply() {
        var gate = PrewarmGate()
        let one = UUID(), two = UUID()
        let first = gate.shouldPrewarm(apple, chat: one)
        let again = gate.shouldPrewarm(apple, chat: one)
        let other = gate.shouldPrewarm(apple, chat: two)
        #expect(first)
        #expect(!again)
        #expect(other, "another chat")
        gate.replyEnded()
        let afterReply = gate.shouldPrewarm(apple, chat: two)
        let local = gate.shouldPrewarm(gguf, chat: two)
        let cloudApple = gate.shouldPrewarm(pcc, chat: two)
        #expect(afterReply)
        #expect(!local)
        #expect(!cloudApple)
        #expect(PrewarmGate.warms(apple))
        #expect(!PrewarmGate.warms(cloud))
        // An Apple model that is not the on-device one (id of another model) is not warmed either.
        #expect(!PrewarmGate.warms(testModel(id: "apple/other")))
    }
}
