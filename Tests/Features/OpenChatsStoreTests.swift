import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// Replies that the test writes piece by piece, in the order they were asked for.
final class LiveScript: ModelProvider, @unchecked Sendable {
    let source = ModelSource.apple
    private let lock = NSLock()
    private var replies: [AsyncThrowingStream<ModelPart, Error>.Continuation] = []

    var count: Int { lock.withLock { replies.count } }

    func availableModels() async throws -> [ModelDescriptor] { [testModel()] }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        ScriptedModel(descriptor) { [self] _ in
            AsyncThrowingStream { reply in lock.withLock { replies.append(reply) } }
        }
    }

    func write(_ text: String) { lock.withLock { replies.last }?.yield(.text(text)) }

    func finish() {
        let reply = lock.withLock { replies.last }
        reply?.yield(.finish(reason: "stop"))
        reply?.finish()
    }
}

@MainActor
struct OpenChatsStoreTests {
    private let store = OpenChatsStore()
    private let screen = UUID()

    @MainActor private struct Rig {
        let script = LiveScript()
        let context: ModelContext
        let registry = ModelRegistry()
        let models: ModelStore

        init() async throws {
            context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
            registry.register(script)
            models = ModelStore(registry: registry, defaults: testDefaults())
            await models.refresh()
        }

        func make(_ thread: ThreadRecord? = nil) -> ChatViewModel {
            ChatViewModel(thread: thread, context: context, registry: registry,
                          settings: AppSettings(defaults: testDefaults()), models: models)
        }

        /// Asks something and waits until the model is asked.
        func ask(_ text: String, in chat: ChatViewModel) async throws {
            let before = script.count
            chat.input = text
            chat.send()
            let isAsked = await waitUntil { script.count == before + 1 }
            try #require(isAsked)
        }
    }

    private func open(_ chat: ChatViewModel, on screen: UUID? = nil) -> ChatViewModel {
        store.open(chat.id, on: screen ?? self.screen) { chat }
    }

    // MARK: - A reply goes on

    @Test func aReplyGoesOnWhenItsScreenIsLeftAndTheScreenThatOpensItAgainCanStopIt() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        try await rig.ask("Hello", in: chat)
        store.close(screen: screen)
        #expect(chat.isStreaming && store.shown.isEmpty)
        rig.script.write("Half of it")
        let again = open(rig.make(chat.thread))
        #expect(again === chat, "the same reply, not a second view model on its chat")
        #expect(await waitUntil { again.messages.last?.content == "Half of it" })
        again.stop()
        await again.finishReplying()
        #expect(!again.isStreaming && again.messages.last?.content == "Half of it" && again.messages.last?.failure == nil)
    }

    @Test func aReplyThatEndsWhileTheUserIsAwayIsSavedAndNotReadAloud() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        var read = 0
        chat.onReplyEnded = { _, _ in read += 1 }
        try await rig.ask("Hello", in: chat)
        let other = open(rig.make())
        #expect(other !== chat && chat.isStreaming, "another chat on this screen")
        rig.script.write("All of it")
        rig.script.finish()
        await chat.finishReplying()
        #expect(chat.messages.last?.content == "All of it" && chat.messages.last?.failure == nil && read == 0)
        #expect(open(chat) === chat && !chat.isAway)
        try await rig.ask("More", in: chat)
        rig.script.write("Yes")
        rig.script.finish()
        await chat.finishReplying()
        #expect(read == 1, "on the screen again, its replies are read")
    }

    @Test func aChatWithNothingGoingOnIsDroppedWhenItIsLeft() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        store.close(screen: screen)
        store.close(screen: screen)
        let made = rig.make()
        #expect(store.open(chat.id, on: screen) { made } === made)
    }

    @Test func twoWindowsOnOneChatShareItAndItIsLeftWithTheLastOfThem() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        let window = UUID()
        #expect(open(rig.make(chat.thread), on: window) !== chat, "another new chat")
        #expect(store.open(chat.id, on: window) { rig.make() } === chat)
        store.close(screen: screen)
        #expect(!chat.isAway && store.shown == [chat.id])
        store.close(screen: window)
        #expect(chat.isAway && store.shown.isEmpty)
    }

    // MARK: - What waits

    @Test func aQueuedMessageOfAChatThatWasLeftWaitsUntilAWindowIsActive() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        let window = UUID()
        store.window(window, isActive: true)
        try await rig.ask("One", in: chat)
        chat.input = "Two"
        chat.enqueue()
        store.close(screen: screen)
        store.window(window, isActive: false)
        rig.script.write("First")
        rig.script.finish()
        #expect(await waitUntil { chat.phase == .idle })
        #expect(chat.queue.items.map(\.text) == ["Two"] && rig.script.count == 1)
        store.window(window, isActive: true)
        #expect(await waitUntil { rig.script.count == 2 })
        #expect(chat.queue.isEmpty)
        store.window(window, isActive: nil)
        chat.stop()
        await chat.finishReplying()
    }

    /// A chat that is nobody's bot, with a tool that asks first.
    private func chatThatAsks(_ rig: AgentRig) -> ChatViewModel {
        let chat = ChatViewModel(
            thread: nil, context: rig.context, registry: rig.registry, settings: rig.settings, models: rig.models,
            toolHost: { [sent = rig.sent] toolContext in
                AgentToolHost(builtIns: [AgentNoteTool(sent: sent)], search: nil, mcp: nil, approver: toolContext.approver)
            },
            approver: rig.approvals, agents: rig.store)
        chat.choose(agentTestModel("apple/foundation", .apple))
        chat.input = "Send the note"
        return chat
    }

    /// The chats that a list shows as waiting for the user.
    private func waiting(_ rig: AgentRig) throws -> [UUID] {
        try rig.context.fetch(FetchDescriptor(predicate: AgentRunRecord.asksUser)).map(\.threadID)
    }

    private func isAsked(_ rig: AgentRig) async -> Bool { await waitUntil { rig.approvals.pending?.request.call.id == "c1" } }

    @Test func aCallThatHasToAskWhileTheUserIsAwayAsksWhenTheChatIsOpenAgain() async throws {
        let rig = try await AgentRig([.call("send_note"), .text("It is sent.")])
        let chat = open(chatThatAsks(rig))
        chat.send()
        store.close(screen: screen)
        await chat.finishReplying()
        #expect(chat.isParked && rig.approvals.pending == nil && rig.sent.next() == 1, "no card without a screen, and nothing is sent")
        #expect(try waiting(rig) == [chat.id], "the list of chats says that it needs an answer")
        chat.resumeWaitingRun()
        #expect(!chat.isBusy, "a hidden screen that hears of new models does not ask either")

        let again = open(chat)
        let hasCard = await isAsked(rig)
        try #require(hasCard)
        rig.approvals.resolveCurrent(.allowOnce)
        await again.finishReplying()
        #expect(again.messages.last?.content == "It is sent." && again.messages.last?.toolSteps.first?.result?.text == "sent 2")
        #expect(try waiting(rig).isEmpty)
    }

    @Test func aCardComesBackWhenTheUserLeavesAndReturnsAtOnce() async throws {
        let rig = try await AgentRig([.call("send_note"), .text("It is sent.")])
        let chat = open(chatThatAsks(rig))
        chat.send()
        let hasCard = await isAsked(rig)
        try #require(hasCard)
        let card = rig.approvals.pending?.id
        store.close(screen: screen)
        _ = open(chat)
        let isBack = await waitUntil { rig.approvals.pending != nil && rig.approvals.pending?.id != card }
        try #require(isBack)
        rig.approvals.resolveCurrent(.deny)
        await chat.finishReplying()
        #expect(chat.messages.last?.toolSteps.first?.result?.text == ToolResult.deniedText)
    }

    // MARK: - What must not go on

    @Test func anotherAccountEndsCloudRepliesAndHoldsWhatIsQueuedButNotDeviceReplies() async throws {
        let rig = try await AgentRig([.hang([.text("a")]), .hang([.text("b")])])
        func writing(_ id: String, _ source: ModelSource) async throws -> ChatViewModel {
            let chat = ChatViewModel(
                thread: nil, context: rig.context, registry: rig.registry, settings: rig.settings, models: rig.models)
            chat.choose(agentTestModel(id, source))
            chat.input = "Hello"
            chat.send()
            let hasText = await waitUntil { !(chat.messages.last?.content ?? "").isEmpty }
            try #require(hasText)
            return open(chat, on: UUID())
        }
        let cloud = try await writing("anyrouter/auto", .anyrouter)
        let device = try await writing("gguf/small", .gguf)
        cloud.input = "Next"
        cloud.enqueue()
        store.accountChanged()
        await cloud.finishReplying()
        #expect(cloud.queueIsHeld && device.isStreaming)
        #expect(rig.script.requests.count == 2, "the queued message does not go out for the other account")
        store.deleteAll()
        await device.finishReplying()
        #expect(!device.isBusy)
    }

    @Test func deletingAChatEndsItsReplyAndSendsNothingMore() async throws {
        let rig = try await Rig()
        let chat = open(rig.make())
        try await rig.ask("Hello", in: chat)
        chat.input = "Next"
        chat.enqueue()
        store.close(screen: screen)
        let thread = try #require(chat.thread)
        let replyID = try #require(chat.messages.last?.id)
        ThreadActions.delete(thread, in: rig.context, chats: store)
        try rig.context.save()
        await chat.finishReplying()
        #expect(!chat.isBusy && !LiveReplies.shared.ids.contains(replyID) && rig.script.count == 1)
    }

    /// A reply goes on after its chat is left, so any number of them can be going when all chats are deleted, also one that a
    /// bot writes by itself. The next word must not reach a deleted message.
    @Test func deletingAllChatsWhileRepliesAreBeingWrittenEndsThem() async throws {
        let rig = try await Rig()
        let left = open(rig.make())
        try await rig.ask("Hello", in: left)
        rig.script.write("Half ")
        let hasText = await waitUntil { left.messages.last?.content == "Half " }
        try #require(hasText)
        left.input = "Next"
        left.enqueue()
        // No store knows this one, like the chat of a bot's own run, or the one on a screen behind another tab.
        let unknown = rig.make()
        _ = open(rig.make())
        try await rig.ask("Hi", in: unknown)
        let replies = [left, unknown].compactMap { $0.messages.last?.id }
        ThreadActions.deleteAll(in: rig.context, chats: store)
        #expect(left.isDiscarded && unknown.isDiscarded && unknown.messages.isEmpty, "a screen that still has it shows nothing of it")
        try rig.context.save()
        rig.script.write("of it")
        rig.script.finish()
        await left.finishReplying()
        await unknown.finishReplying()
        #expect(!left.isBusy && !unknown.isBusy && LiveReplies.shared.ids.isDisjoint(with: replies))
        #expect(rig.script.count == 2, "what was queued is not sent")
        #expect(try rig.context.fetch(FetchDescriptor<MessageRecord>()).isEmpty)
        #expect(try rig.context.fetch(FetchDescriptor<AgentRunRecord>()).isEmpty)
    }

    /// Its question was in the chat, so nobody can answer it any more.
    @Test func aBotDoesNotWaitForAnAnswerInAChatThatWasDeleted() async throws {
        let rig = try await AgentRig([.call("send_note")])
        let agent = try rig.makeAgent()
        try await rig.runner.start(agent.id).task.value
        try #require(rig.store.waitingAgentIDs == [agent.id])
        ThreadActions.deleteAll(in: rig.context, chats: store)
        rig.store.settleRuns(now: rig.now)
        #expect(rig.store.waitingAgentIDs.isEmpty && rig.store.runs(for: agent.id).first?.status == .cancelled)
    }

    /// The model is not asked yet: the tools for the question are still being picked.
    @Test func deletingAChatBeforeItsReplyStartsEndsItToo() async throws {
        let rig = try await AgentRig()
        let chat = open(ChatViewModel(
            thread: nil, context: rig.context, registry: rig.registry, settings: rig.settings, models: rig.models,
            toolHost: { [sent = rig.sent] toolContext in
                let tools: [any BuiltInTool] = [AgentNoteTool(sent: sent), AgentPageTool(sent: sent, name: "read_page")]
                return AgentToolHost(builtIns: tools, search: nil, mcp: nil, approver: toolContext.approver)
            }))
        chat.choose(agentTestModel("apple/foundation", .apple))
        chat.toolRouter = { _, _ in
            try? await Task.sleep(for: .seconds(60))
            return nil
        }
        chat.input = "Hello"
        let sending = try #require(chat.send())
        let thread = try #require(chat.thread)
        ThreadActions.delete(thread, in: rig.context, chats: store)
        try rig.context.save()
        await sending.value
        #expect(!chat.isBusy && rig.script.requests.isEmpty)
    }
}
