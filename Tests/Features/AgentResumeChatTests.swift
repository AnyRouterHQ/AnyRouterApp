import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private final class RunCount: @unchecked Sendable {
    private let lock = NSLock()
    private var raw = 0
    var value: Int { lock.withLock { raw } }
    func add() { lock.withLock { raw += 1 } }
}

private struct SendNote: BuiltInTool {
    let runs: RunCount
    let name = "send_note"
    let title = "Send note"
    let summary = "Sends a note."
    let description = "Sends a note."
    let schema: JSONSchema = #"{"type":"object"}"#
    let sideEffect = ToolSideEffect.external

    func run(_ arguments: JSONValue) async throws -> String {
        runs.add()
        return "sent"
    }
}

private final class RoundScript: ChatModel, @unchecked Sendable {
    let descriptor = testModel()
    private let lock = NSLock()
    private var scripts: [[ModelPart]]
    private var asked: [[AgentRound]] = []
    private var thought: [Bool] = []

    init(_ scripts: [[ModelPart]]) { self.scripts = scripts }

    var requests: [[AgentRound]] { lock.withLock { asked } }
    var thinking: [Bool] { lock.withLock { thought } }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let rounds = request.runRounds
        let events = lock.withLock { () -> [ModelPart] in
            asked.append(rounds)
            thought.append(request.settings.thinking)
            return scripts.isEmpty ? [.finish(reason: "stop")] : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

private struct LoopEngine: ModelProvider {
    let source = ModelSource.apple
    let script: RoundScript
    var listed = testModelWithTools()

    func availableModels() async throws -> [ModelDescriptor] { [listed] }

    func model(for descriptor: ModelDescriptor) -> any ChatModel { LoopModel(descriptor: descriptor, script: script) }
}

private struct LoopModel: ChatModel {
    let descriptor: ModelDescriptor
    let script: RoundScript
    let traits = ModelTraits(maxToolRounds: 4)

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        script.stream(request)
    }
}

private func storeURL() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appending(path: "chats.store")
}

@MainActor
private func launch(
    _ engine: any ModelProvider, url: URL, thread threadID: UUID?, runs: RunCount, approver: ToolApprovalCenter,
    save: @escaping (ModelContext) throws -> Void = { try $0.save() }
) async throws -> (vm: ChatViewModel, context: ModelContext) {
    let registry = ModelRegistry()
    registry.register(engine)
    let models = ModelStore(registry: registry, defaults: testDefaults())
    await models.refresh()
    let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
    AgentRunSweep.run(context)
    let thread = try threadID.flatMap { id in
        try context.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == id })).first
    }
    let vm = ChatViewModel(
        thread: thread, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
        toolHost: { toolContext in
            AgentToolHost(builtIns: [SendNote(runs: runs)], search: nil, mcp: nil, approver: toolContext.approver)
        },
        approver: approver, save: save)
    return (vm, context)
}

@MainActor
private func seed(_ url: URL, step: ToolStep, status: AgentRunStatus, rounds: [AgentSavedRound]) throws -> UUID {
    let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
    let thread = ThreadRecord(modelID: testModelWithTools().id)
    context.insert(thread)
    let question = MessageRecord(role: .user, content: "Send the note", createdAt: Date(timeIntervalSinceNow: -10))
    let reply = MessageRecord(role: .assistant, content: "Sending. ")
    for message in [question, reply] {
        context.insert(message)
        message.thread = thread
    }
    reply.toolSteps = [step]
    reply.failure = ReplyFailure(kind: .interrupted, detail: "The app closed while this reply was being written.")
    let run = AgentRunRecord(threadID: thread.id, messageID: reply.id, modelID: testModelWithTools().id)
    run.status = status
    run.node = status == .awaitingApproval ? .approve : .act
    run.state = AgentRunState(rounds: rounds, sideEffects: [step.call.id: .external])
    context.insert(run)
    try context.save()
    return thread.id
}

@MainActor
private final class AskedSources {
    var list: [Set<String>] = []
}

/// A chat with a question about a tool of a server that is not connected yet.
@MainActor
private final class AwayServer {
    let runs = RunCount()
    let center = ToolApprovalCenter()
    let isConnected = Flag()
    let asked = AskedSources()
    let context: ModelContext
    private let thread: ThreadRecord?
    private let registry: ModelRegistry
    private let models: ModelStore

    init(_ call: ToolCall) async throws {
        let url = try storeURL()
        let threadID = try seed(
            url, step: ToolStep(call: call, result: nil, sourceID: "server"), status: .awaitingApproval, rounds: [])
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(models: [testModelWithTools()], chunks: ["It is sent."]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
        thread = try context.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == threadID })).first
        (self.registry, self.models, self.context) = (registry, models, context)
    }

    func open() -> ChatViewModel {
        ChatViewModel(
            thread: thread, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { [runs, isConnected] toolContext in
                guard isConnected.value else { return nil }
                return AgentToolHost(builtIns: [SendNote(runs: runs)], search: nil, mcp: nil, approver: toolContext.approver)
            },
            approver: center,
            connectTools: { [asked, isConnected] sources in
                asked.list.append(sources)
                return Task { while !isConnected.value { try? await Task.sleep(for: .milliseconds(5)) } }
            })
    }
}

@MainActor
struct AgentResumeChatTests {
    private let call = ToolCall(id: "c1", name: "send_note", argumentsJSON: "{}")
    private let sent = ToolResult(callID: "c1", name: "send_note", text: "sent", isError: false)

    private func storedRuns(_ context: ModelContext) throws -> [AgentRunRecord] {
        try context.fetch(FetchDescriptor<AgentRunRecord>())
    }

    @Test func aWaitingApprovalComesBackAfterARelaunchAndAllowRunsTheToolOnce() async throws {
        let url = try storeURL()
        let runs = RunCount()
        let alive = Flag()
        alive.value = true
        let first = RoundScript([[.text("Sending. "), .toolCall(call), .finish(reason: "tool_calls")]])
        let firstCenter = ToolApprovalCenter()
        let before = try await launch(
            LoopEngine(script: first), url: url, thread: nil, runs: runs, approver: firstCenter,
            save: { if alive.value { try $0.save() } })
        before.vm.input = "Send the note"
        _ = try #require(before.vm.send())
        #expect(await waitUntil { firstCenter.pending?.request.call.id == "c1" && before.vm.messages.last?.toolSteps.count == 1 })
        let waiting = try #require(try storedRuns(before.context).first)
        #expect(waiting.status == .awaitingApproval && waiting.node == .approve)
        #expect(waiting.state.rounds == [AgentSavedRound(text: "Sending. ", calls: [call])])
        #expect(waiting.state.sideEffects == ["c1": .external])
        let threadID = try #require(before.vm.thread?.id)
        let replyID = try #require(before.vm.messages.last?.id)
        alive.value = false
        LiveReplies.shared.end(replyID)

        let second = RoundScript([[.text("It is sent."), .finish(reason: "stop")]])
        let center = ToolApprovalCenter()
        let after = try await launch(LoopEngine(script: second), url: url, thread: threadID, runs: runs, approver: center)
        #expect(await waitUntil { center.pending?.request.call.id == "c1" }, "the card is back")
        let reply = try #require(after.vm.messages.last)
        #expect(reply.id == replyID && reply.toolSteps.map(\.id) == ["c1"], "on the step it waited on")
        #expect(after.vm.phase == .streaming && runs.value == 0)

        center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { after.vm.phase == .idle })
        #expect(runs.value == 1, "Allow runs the tool exactly once")
        #expect(reply.toolSteps == [ToolStep(call: call, result: sent, sourceID: ToolSourceCatalog.device.id, approval: .allowOnce)])
        #expect(second.requests == [[AgentRound(text: "Sending. ", calls: [call], results: [sent])]], "round 2's request holds the result")
        #expect(reply.content == "Sending. It is sent." && reply.failure == nil)
        #expect(try storedRuns(after.context).isEmpty, "a run that ends is deleted")
    }

    /// The switch is moved the other way while the run waits: the run keeps what it started with. A run an older version
    /// saved without it goes on without thinking.
    @Test(arguments: [(started: Optional(true), thinks: true), (Optional(false), false), (nil, false)])
    func aWaitingRunKeepsItsThinkingSwitchOverARelaunch(started: Bool?, thinks: Bool) async throws {
        var model = testModelWithTools()
        model.cloud = thinkingCloudModel().cloud
        let url = try storeURL()
        let alive = Flag()
        alive.value = true
        let first = RoundScript([[.text("Sending. "), .toolCall(call), .finish(reason: "tool_calls")]])
        let firstCenter = ToolApprovalCenter()
        let before = try await launch(
            LoopEngine(script: first, listed: model), url: url, thread: nil, runs: RunCount(), approver: firstCenter,
            save: { if alive.value { try $0.save() } })
        before.vm.setThinkingEnabled(started == true)
        before.vm.input = "Send the note"
        _ = try #require(before.vm.send())
        #expect(await waitUntil { firstCenter.pending?.request.call.id == "c1" && before.vm.messages.last?.toolSteps.count == 1 })
        #expect(first.thinking == [started == true])
        let asked = try #require(before.vm.messages.last)
        #expect(asked.thinkingWasOn == (started == true))
        asked.thinkingWasOn = started
        before.vm.setThinkingEnabled(!thinks)
        let threadID = try #require(before.vm.thread?.id)
        alive.value = false
        LiveReplies.shared.end(asked.id)

        let second = RoundScript([[.text("It is sent."), .finish(reason: "stop")]])
        let center = ToolApprovalCenter()
        let after = try await launch(
            LoopEngine(script: second, listed: model), url: url, thread: threadID, runs: RunCount(), approver: center)
        #expect(await waitUntil { center.pending?.request.call.id == "c1" })
        #expect(after.vm.thinkingEnabled == !thinks)
        center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { after.vm.phase == .idle })
        #expect(second.thinking == [thinks])
        #expect(after.vm.messages.last?.content == "Sending. It is sent.")
    }

    @Test func anApprovedWriteWithNoResultIsNotRunAgainAfterARelaunch() async throws {
        let url = try storeURL()
        let threadID = try seed(
            url, step: ToolStep(call: call, result: nil, approval: .allowOnce), status: .running,
            rounds: [AgentSavedRound(text: "Sending. ", calls: [call])])
        let runs = RunCount()
        let center = ToolApprovalCenter()
        let after = try await launch(LoopEngine(script: RoundScript([])), url: url, thread: threadID, runs: runs, approver: center)
        let reply = try #require(after.vm.messages.last)
        #expect(runs.value == 0)
        #expect(center.pending == nil && after.vm.phase == .idle, "nothing goes on by itself")
        #expect(reply.toolSteps.first?.result?.text == ToolRowLogic.unfinishedText)
        #expect(ToolRowLogic.title(for: reply.toolSteps[0]) == "Used send note may not have finished")
        #expect(try storedRuns(after.context).first?.status == .interrupted)
    }

    /// Apple's framework loop cannot be entered again: Allow runs the tool, then a new turn gets the earlier text and the
    /// result as text (agent design 1.3, Apple row).
    @Test func anAppleRunGoesOnAsANewTurnAfterARelaunch() async throws {
        let url = try storeURL()
        let threadID = try seed(url, step: ToolStep(call: call, result: nil), status: .awaitingApproval, rounds: [])
        let runs = RunCount()
        let center = ToolApprovalCenter()
        let engine = ScriptedEngine(models: [testModelWithTools()], chunks: ["It is sent."])
        let after = try await launch(engine, url: url, thread: threadID, runs: runs, approver: center)
        #expect(await waitUntil { center.pending?.request.call.id == "c1" }, "the card is back")
        center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { after.vm.phase == .idle })
        #expect(runs.value == 1)
        let reply = try #require(after.vm.messages.last)
        #expect(reply.content == "Sending. It is sent.")
        #expect(reply.toolSteps.count == 1 && reply.toolSteps.first?.result == sent && reply.toolSteps.first?.approval == .allowOnce)
        #expect(engine.messagesSeen.lastTexts == [Agent.continuationText([sent])])
    }

    /// After a launch no tool server is connected, and a call that is allowed before that would find no such tool. The chat is
    /// busy meanwhile, so a message does not push the question out of sight.
    @Test func aWaitingCallOfAToolServerWaitsForItsServer() async throws {
        let rig = try await AwayServer(call)
        let vm = rig.open()
        vm.resumeWaitingRun()
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.center.pending == nil && rig.asked.list == [["server"]], "asked for once")
        let reply = try #require(vm.messages.last)
        #expect(vm.phase == .streaming && LiveReplies.shared.ids.contains(reply.id))
        vm.input = "And then?"
        #expect(vm.send() == nil)
        vm.enqueue()
        #expect(vm.messages.count == 2 && vm.queue.items.map(\.text) == ["And then?"])
        rig.isConnected.value = true
        #expect(await waitUntil { rig.center.pending?.request.call.id == "c1" })
        rig.center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { vm.phase == .idle && vm.messages.count == 4 })
        #expect(rig.runs.value == 1 && reply.toolSteps.first?.result == sent && vm.queue.isEmpty)
        #expect(vm.messages.map(\.content).suffix(2) == ["And then?", "It is sent."])
    }

    @Test func aRunThatEndedWhileItsServerConnectedDoesNotGoOn() async throws {
        let rig = try await AwayServer(call)
        let vm = rig.open()
        let reply = try #require(vm.messages.last)
        vm.input = "And then?"
        vm.enqueue()
        for run in try storedRuns(rig.context) { rig.context.delete(run) }
        try rig.context.save()
        rig.isConnected.value = true
        #expect(await waitUntil { vm.phase == .idle && vm.messages.count == 4 }, "what was queued goes out")
        #expect(rig.center.pending == nil && reply.toolSteps.first?.result == nil && !LiveReplies.shared.ids.contains(reply.id))
    }

    /// The same end as Stop with the card on the screen, without a wait for the server.
    @Test func stopEndsAReplyThatWaitsForItsServer() async throws {
        let rig = try await AwayServer(call)
        let vm = rig.open()
        let reply = try #require(vm.messages.last)
        vm.input = "And then?"
        vm.enqueue()
        vm.stop()
        #expect(await waitUntil { vm.phase == .idle })
        #expect(reply.toolSteps.first?.result?.text == ToolRowLogic.cancelledText && reply.failure == nil)
        #expect(try storedRuns(rig.context).isEmpty && vm.queueIsHeld)
        rig.isConnected.value = true
        try await Task.sleep(for: .milliseconds(30))
        #expect(vm.phase == .idle && rig.center.pending == nil && rig.runs.value == 0)
    }

    @Test func stopWithNothingLeftToEndSendsWhatIsQueued() async throws {
        let rig = try await AwayServer(call)
        let vm = rig.open()
        vm.input = "And then?"
        vm.enqueue()
        for run in try storedRuns(rig.context) { rig.context.delete(run) }
        try rig.context.save()
        let item = try #require(vm.queue.items.first)
        vm.sendQueuedNow(item.id)
        #expect(await waitUntil { vm.phase == .idle && vm.messages.last?.content == "It is sent." })
        #expect(vm.queue.isEmpty && vm.messages.count == 4)
    }

    /// Nothing starts in a chat that is no longer shown, and the question is there when it opens again.
    @Test func aChatThatIsLeftWhileItWaitsForAServerKeepsItsQuestion() async throws {
        let rig = try await AwayServer(call)
        let vm = rig.open()
        vm.leave()
        #expect(vm.phase == .idle)
        rig.isConnected.value = true
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.center.pending == nil && vm.phase == .idle)
        #expect(try storedRuns(rig.context).map(\.status) == [.awaitingApproval])
        let again = rig.open()
        #expect(await waitUntil { rig.center.pending?.request.call.id == "c1" })
        rig.center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { again.phase == .idle })
        #expect(rig.runs.value == 1)
    }

    /// A chat restored at launch opens before the device models are listed: the run goes on once they are, and only once.
    @Test func aWaitingRunGoesOnOnceItsModelIsListed() async throws {
        let url = try storeURL()
        let threadID = try seed(url, step: ToolStep(call: call, result: nil), status: .awaitingApproval, rounds: [])
        let runs = RunCount()
        let center = ToolApprovalCenter()
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(models: [testModelWithTools()], chunks: ["It is sent."]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
        let thread = try context.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == threadID })).first
        let vm = ChatViewModel(
            thread: thread, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { toolContext in
                AgentToolHost(builtIns: [SendNote(runs: runs)], search: nil, mcp: nil, approver: toolContext.approver)
            },
            approver: center)
        #expect(vm.phase == .idle && center.pending == nil, "no model listed yet")
        await models.refresh()
        vm.resumeWaitingRun()
        #expect(await waitUntil { center.pending?.request.call.id == "c1" })
        vm.resumeWaitingRun()
        #expect(vm.messages.last?.toolSteps.count == 1, "a second call while it streams does nothing")
        center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { vm.phase == .idle })
        #expect(runs.value == 1)
    }
}
