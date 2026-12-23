import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private struct TwoToolHost: ToolHost {
    var specs: [ToolSpec] = [
        ToolSpec(name: "calculator", title: nil, description: "math", schema: "{}", isReadOnly: true),
        ToolSpec(name: "web_search", title: nil, description: "web", schema: "{}", isReadOnly: true),
    ]

    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "", isError: false)
    }

    func sourceID(forTool name: String) -> String? { nil }
    func willRun(_ text: String, calls: [ToolCall]) async {}
    func recitation() async -> String? { nil }
    func runEnded(sending rounds: [AgentRound]) async {}
}

private actor RouterGate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

@MainActor
struct ChatViewModelTests {
    private struct Rig {
        let vm: ChatViewModel
        let engine: ScriptedEngine
        let context: ModelContext
        let registry: ModelRegistry
        let models: ModelStore

        @MainActor func reopen() -> ChatViewModel {
            ChatViewModel(thread: vm.thread, context: context, registry: registry,
                          settings: AppSettings(defaults: testDefaults()), models: models)
        }
    }

    private func rig(_ engine: ScriptedEngine, withModel: Bool = true) async throws -> Rig {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        if withModel { await models.refresh() }
        let vm = ChatViewModel(thread: nil, context: context, registry: registry,
                               settings: AppSettings(defaults: testDefaults()), models: models)
        return Rig(vm: vm, engine: engine, context: context, registry: registry, models: models)
    }

    private func twoModels() -> ScriptedEngine {
        var engine = ScriptedEngine(models: [testModel(id: "a"), testModel(id: "b")])
        engine.numberedReplies = true
        return engine
    }

    @Test func severalToolMatchesCanBeNarrowedBeforeTheReply() async throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(chunks: ["4"]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()),
            models: models, toolHost: { _ in TwoToolHost() })
        vm.toolRouter = { _, names in names.contains("calculator") ? ["calculator"] : nil }
        vm.input = "What is 2 + 2?"
        await vm.send()?.value
        #expect(vm.messages.contains { $0.role == .assistant && $0.content == "4" })
    }

    @Test func theChatIsBusyAndStoppableWhileTheToolRouterWaits() async throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let engine = ScriptedEngine(chunks: ["4"])
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()),
            models: models, toolHost: { _ in TwoToolHost() })
        let gate = RouterGate()
        vm.toolRouter = { _, _ in
            await gate.wait()
            return nil
        }
        vm.input = "What is 2 + 2?"
        let task = try #require(vm.send())
        #expect(vm.isStreaming, "the chat is not idle while the router decides")
        vm.input = "again"
        #expect(!vm.canSend)
        #expect(vm.send() == nil)
        vm.stop()
        await gate.release()
        await task.value
        #expect(vm.phase == .idle)
        #expect(vm.canSend)
        #expect(vm.messages.map(\.role) == [.user], "no reply was started")
        #expect(engine.calls.next() == 1, "the model was never asked")
    }

    @Test func aReplyStillEndsWhenTheScreenDropsItsViewModelAfterStop() async throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(chunks: ["partial"], hangs: true))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        var vm: ChatViewModel? = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
        vm?.input = "Hi"
        let task = try #require(vm?.send())
        let stored = try context.fetch(FetchDescriptor<MessageRecord>())
        let reply = try #require(stored.first { $0.role == .assistant })
        let replyID = reply.id
        #expect(await waitUntil { reply.content == "partial" })
        vm?.stop()
        vm = nil
        await task.value
        #expect(!LiveReplies.shared.ids.contains(replyID))
        #expect(reply.failure == nil, "the reply was finished, not left as interrupted")
        #expect(try context.fetch(FetchDescriptor<AgentRunRecord>()).isEmpty)
    }

    @Test func sendStreamsReplyIntoNewThread() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["Hel", "lo"]))
        var created: UUID?
        r.vm.onThreadCreated = { created = $0 }
        r.vm.input = "Hi there"
        await r.vm.send()?.value
        #expect(r.vm.messages.map(\.role) == [.user, .assistant])
        #expect(r.vm.messages.last?.content == "Hello")
        #expect(r.vm.thread?.title == "Hi there")
        #expect(created == r.vm.thread?.id)
        #expect(r.vm.phase == .idle)
        #expect(r.vm.input.isEmpty)
    }

    @Test func blankInputDoesNotSend() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["x"]))
        r.vm.input = "   "
        #expect(r.vm.send() == nil)
        #expect(r.vm.thread == nil)
    }

    @Test func sendWithoutModelReportsErrorAndKeepsInput() async throws {
        let r = try await rig(ScriptedEngine(), withModel: false)
        r.vm.input = "Hi"
        #expect(r.vm.send() == nil)
        #expect(r.vm.errorMessage != nil)
        #expect(r.vm.input == "Hi")
    }

    @Test func stopCancelsEngineAndKeepsPartialReply() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["partial"], hangs: true))
        r.vm.input = "Hi"
        let task = try #require(r.vm.send())
        #expect(await waitUntil { r.vm.messages.last?.content == "partial" })
        #expect(r.vm.isStreaming)
        r.vm.stop()
        await task.value
        #expect(r.vm.phase == .idle)
        #expect(r.vm.messages.last?.content == "partial")
        #expect(await waitUntil { r.engine.terminated.value })
    }

    @Test func deletingTheThreadWhileItStreamsEndsQuietly() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["partial"], hangs: true))
        r.vm.input = "Hi"
        let task = try #require(r.vm.send())
        #expect(await waitUntil { r.vm.messages.last?.content == "partial" })
        let thread = try #require(r.vm.thread)
        r.context.delete(thread)
        try r.context.save()
        r.vm.stop()
        await task.value
        #expect(r.vm.phase == .idle)
        #expect(r.vm.errorMessage == nil)
        #expect(await waitUntil { r.engine.terminated.value })
    }

    @Test func stopBeforeFirstTokenRemovesEmptyReply() async throws {
        let r = try await rig(ScriptedEngine(hangs: true))
        r.vm.input = "Hi"
        let task = try #require(r.vm.send())
        #expect(r.vm.isStreaming)
        r.vm.stop()
        await task.value
        #expect(r.vm.messages.map(\.role) == [.user])
        #expect(r.vm.phase == .idle)
    }

    @Test func engineFailureKeepsPartialAndPutsTheFailureOnTheReply() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["half"], failure: "rate limit exceeded"))
        r.vm.input = "Hi"
        await r.vm.send()?.value
        #expect(r.vm.messages.last?.content == "half")
        #expect(r.vm.messages.last?.failure == ReplyFailure(kind: .rateLimited, detail: "rate limit exceeded"))
        #expect(r.vm.errorMessage == nil, "the failure shows in the reply, not in the banner over the composer")
        #expect(r.vm.phase == .idle)
    }

    /// A reply the app was closed in the middle of (iOS ended it, or the person did) has no callback: the marker saved with
    /// the reply when it started is what the next launch finds. A reply that ends clears it.
    @Test func aReplyCarriesTheInterruptedMarkerWhileItStreamsAndLosesItWhenItEnds() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["partial"], hangs: true))
        r.vm.input = "Hi"
        let task = try #require(r.vm.send())
        #expect(await waitUntil { r.vm.messages.last?.content == "partial" })
        let reopened = r.reopen()
        #expect(reopened.messages.last?.failure?.kind == .interrupted, "a relaunch now would show the reply as interrupted")
        r.vm.stop()
        await task.value
        #expect(r.vm.messages.last?.content == "partial")
        #expect(r.vm.messages.last?.failure == nil, "a reply that ended is not interrupted")
    }

    @Test func aFailedReplyIsStillThereWhenTheChatIsOpenedAgain() async throws {
        let r = try await rig(ScriptedEngine(failure: "boom"))
        r.vm.input = "Hi"
        await r.vm.send()?.value
        let again = r.reopen()
        #expect(again.messages.map(\.role) == [.user, .assistant])
        #expect(again.messages.last?.failure == ReplyFailure(kind: .unknown, detail: "boom"))
        #expect(again.canRegenerate)
    }

    @Test func aSendAfterAFailedReplyLeavesTheEmptyFailedReplyOutOfTheHistory() async throws {
        let r = try await rig(ScriptedEngine(failure: "boom"))
        r.vm.input = "First"
        await r.vm.send()?.value
        r.vm.input = "Second"
        await r.vm.send()?.value
        #expect(r.vm.thread?.orderedMessages.map(\.role) == [.user, .user], "an empty failed reply is not sent as an assistant turn")
        #expect(r.vm.messages.map(\.role) == [.user, .assistant, .user, .assistant], "but it stays in the chat")
    }

    @Test func cannotSendWhileStreaming() async throws {
        let r = try await rig(ScriptedEngine(chunks: ["a"], hangs: true))
        r.vm.input = "one"
        let task = try #require(r.vm.send())
        r.vm.input = "two"
        #expect(!r.vm.canSend)
        #expect(r.vm.send() == nil)
        r.vm.stop()
        await task.value
    }

    @Test func regenerateReplacesLastReply() async throws {
        var engine = ScriptedEngine()
        engine.numberedReplies = true
        let r = try await rig(engine)
        r.vm.input = "Hi"
        await r.vm.send()?.value
        #expect(r.vm.messages.last?.content == "reply 1")
        await r.vm.regenerate()?.value
        #expect(r.vm.messages.map(\.role) == [.user, .assistant])
        #expect(r.vm.messages.last?.content == "reply 2")
    }

    @Test func switchingMidThreadKeepsHistoryAndTheNextReplyUsesTheNewModel() async throws {
        let r = try await rig(twoModels())
        r.vm.input = "one"
        await r.vm.send()?.value
        #expect(r.vm.model?.id == "a")
        r.vm.choose(testModel(id: "b"))
        r.vm.input = "two"
        await r.vm.send()?.value
        #expect(r.engine.usedModels.values == ["a", "b"])
        #expect(r.vm.messages.map(\.content) == ["one", "reply 1", "two", "reply 2"])
        #expect(r.vm.thread?.modelID == "b")
    }

    @Test func eachReplyShowsTheModelThatWroteIt() async throws {
        let r = try await rig(twoModels())
        r.vm.input = "one"
        await r.vm.send()?.value
        r.vm.choose(testModel(id: "b"))
        r.vm.input = "two"
        await r.vm.send()?.value
        let names = r.vm.messages.filter { $0.role == .assistant }.map(\.modelName)
        #expect(names == ["a", "b"])
    }

    @Test func aPickBeforeTheFirstMessageIsSavedOnTheNewThread() async throws {
        let r = try await rig(twoModels())
        r.vm.choose(testModel(id: "b"))
        r.vm.input = "hi"
        await r.vm.send()?.value
        #expect(r.engine.usedModels.values == ["b"])
        #expect(r.vm.thread?.modelID == "b")
    }

    @Test func aPickIsSavedBeforeTheToolRouterDecides() async throws {
        let r = try await rig(twoModels())
        r.vm.toolRouter = { _, _ in nil }
        r.vm.choose(testModel(id: "b"))
        r.vm.input = "hi"
        let reply = try #require(r.vm.send())
        #expect(r.vm.thread?.modelID == "b", "the reply has not started, and the chat may be left now")
        await reply.value
        #expect(r.engine.usedModels.values == ["b"])
    }

    @Test func aPickInOneChatLeavesNewChatsAndOtherChatsAsTheyWere() async throws {
        let r = try await rig(twoModels())
        r.vm.input = "first"
        await r.vm.send()?.value
        let other = ChatViewModel(thread: nil, context: r.context, registry: r.registry,
                                  settings: AppSettings(defaults: testDefaults()), models: r.models)
        other.choose(testModel(id: "b"))
        #expect(other.model?.id == "b")
        #expect(r.models.selected?.id == "a", "only Settings changes the default")
        let fresh = ChatViewModel(thread: nil, context: r.context, registry: r.registry,
                                  settings: AppSettings(defaults: testDefaults()), models: r.models)
        #expect(fresh.model?.id == "a")
        #expect(r.vm.model?.id == "a")
        #expect(r.reopen().model?.id == "a")
    }

    @Test func reopeningAThreadRestoresItsModelEvenWhenTheDefaultMovedOn() async throws {
        let r = try await rig(twoModels())
        r.vm.choose(testModel(id: "b"))
        r.vm.input = "hi"
        await r.vm.send()?.value
        r.models.select(testModel(id: "a"))
        #expect(r.reopen().model?.id == "b")
    }

    @Test func switchingModelDuringAStreamKeepsThatStreamOnTheOldModel() async throws {
        var engine = twoModels()
        engine.chunks = ["partial"]
        engine.numberedReplies = false
        engine.hangs = true
        let r = try await rig(engine)
        r.vm.input = "hi"
        let task = try #require(r.vm.send())
        r.vm.choose(testModel(id: "b"))
        r.vm.stop()
        await task.value
        #expect(r.engine.usedModels.values == ["a"])
        #expect(r.vm.model?.id == "b")
    }

    @Test func regenerateAfterSwitchingUsesTheNewModel() async throws {
        let r = try await rig(twoModels())
        r.vm.input = "hi"
        await r.vm.send()?.value
        r.vm.choose(testModel(id: "b"))
        await r.vm.regenerate()?.value
        #expect(r.engine.usedModels.values == ["a", "b"])
        #expect(r.vm.messages.last?.modelName == "b")
    }

    @Test func textHeldForBatchingIsKeptWholeAndInOrderWhenAToolCallArrives() async throws {
        let call = ToolCall(id: "c", name: "web_search", argumentsJSON: "{}")
        let r = try await rig(ScriptedEngine(chunks: ["a", "b", "c"], deltas: [.toolCall(call)]))
        r.vm.input = "hi"
        await r.vm.send()?.value
        #expect(r.vm.messages.last?.content == "abc")
        #expect(r.vm.messages.last?.toolSteps.count == 1)
    }

    /// `.wrote` is a local model's raw round text with its inline calls, for the Agent's next request only. The chat never
    /// shows it or saves it with the reply.
    @Test func aRoundsRawTextIsNeitherShownNorSaved() async throws {
        let raw = #"Looking. <tool_call>{"name": "web_search", "arguments": {}}</tool_call>"#
        let r = try await rig(ScriptedEngine(chunks: ["Looking."], deltas: [.wrote(raw)]))
        r.vm.input = "hi"
        await r.vm.send()?.value
        let reply = try #require(r.vm.messages.last)
        #expect(reply.content == "Looking.")
        #expect(reply.reasoning == nil)
        #expect(reply.toolSteps.isEmpty)
        #expect(!reply.chatMessage.content.contains("tool_call"))
    }

    @Test func aLocalModelShowsLoadingUntilItsFirstTokenArrives() async throws {
        let local = testModel(id: "gguf/org/m/m.gguf", source: .gguf)
        let r = try await rig(ScriptedEngine(source: .gguf, models: [local], hangs: true))
        r.vm.input = "hi"
        let task = r.vm.send()
        #expect(r.vm.loadingModelName == local.shortName)
        r.vm.stop()
        await task?.value
        #expect(r.vm.loadingModelName == nil, "nothing is loading once the reply has ended")
    }

    @Test func theLoadingStateEndsWithTheFirstToken() async throws {
        let local = testModel(id: "gguf/org/m/m.gguf", source: .gguf)
        let r = try await rig(ScriptedEngine(source: .gguf, models: [local], chunks: ["x"], hangs: true))
        r.vm.input = "hi"
        let task = r.vm.send()
        #expect(await waitUntil { r.vm.messages.last?.content == "x" })
        #expect(r.vm.loadingModelName == nil)
        r.vm.stop()
        await task?.value
    }

    @Test func aModelThatIsNotLocalNeverShowsLoading() async throws {
        let r = try await rig(ScriptedEngine(chunks: [], hangs: true))
        r.vm.input = "hi"
        let task = r.vm.send()
        #expect(r.vm.loadingModelName == nil)
        r.vm.stop()
        await task?.value
    }

    private func threadWithModel(_ id: String, in r: Rig) -> ChatViewModel {
        let thread = ThreadRecord(title: "Old", modelID: id)
        r.context.insert(thread)
        return ChatViewModel(thread: thread, context: r.context, registry: r.registry,
                             settings: AppSettings(defaults: testDefaults()), models: r.models)
    }

    @Test func anUnusableThreadModelFallsBackToTheDefaultWithOneLineNotice() async throws {
        let r = try await rig(twoModels())
        let vm = threadWithModel("gone/model", in: r)
        #expect(vm.model?.id == "a")
        let notice = try #require(vm.modelNotice)
        #expect(notice.hasSuffix("Using a."))
        #expect(!notice.contains("\n"))
    }

    @Test func noNoticeForAUsableModelANewChatOrBeforeModelsLoad() async throws {
        let r = try await rig(twoModels())
        #expect(threadWithModel("b", in: r).modelNotice == nil)
        #expect(r.vm.modelNotice == nil)
        let unloaded = try await rig(twoModels(), withModel: false)
        #expect(threadWithModel("b", in: unloaded).modelNotice == nil)
    }

    @Test func pickingAModelClearsTheNoticeAndSendingAlsoDoes() async throws {
        let r = try await rig(twoModels())
        let sent = threadWithModel("gone/model", in: r)
        sent.input = "hi"
        await sent.send()?.value
        #expect(sent.modelNotice == nil)
        #expect(sent.thread?.modelID == "a")

        let picked = threadWithModel("gone/model", in: r)
        picked.choose(testModel(id: "b"))
        #expect(picked.modelNotice == nil)
        #expect(picked.model?.id == "b")
    }

    @Test func withNothingUsableTheNoticeAsksForAModel() async throws {
        let r = try await rig(ScriptedEngine(models: [testModel(id: "a", installed: false)]))
        let vm = threadWithModel("gone/model", in: r)
        #expect(vm.model == nil)
        #expect(vm.modelNotice?.contains("Choose") == true)
    }
}
