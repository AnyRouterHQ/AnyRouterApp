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

    init(_ scripts: [[ModelPart]]) { self.scripts = scripts }

    var requests: [[AgentRound]] { lock.withLock { asked } }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let rounds = request.runRounds
        let events = lock.withLock { () -> [ModelPart] in
            asked.append(rounds)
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

    func availableModels() async throws -> [ModelDescriptor] { [testModelWithTools()] }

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

    /// After a launch no tool server is connected, and a call that is allowed before that would find no such tool.
    @Test func aWaitingCallOfAToolServerWaitsForItsServer() async throws {
        let url = try storeURL()
        let threadID = try seed(
            url, step: ToolStep(call: call, result: nil, sourceID: "server"), status: .awaitingApproval, rounds: [])
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(models: [testModelWithTools()], chunks: ["It is sent."]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
        let thread = try context.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == threadID })).first
        let (runs, center, isConnected) = (RunCount(), ToolApprovalCenter(), Flag())
        let asked = AskedSources()
        let vm = ChatViewModel(
            thread: thread, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { toolContext in
                guard isConnected.value else { return nil }
                return AgentToolHost(builtIns: [SendNote(runs: runs)], search: nil, mcp: nil, approver: toolContext.approver)
            },
            approver: center,
            connectTools: { sources in
                asked.list.append(sources)
                return Task { while !isConnected.value { try? await Task.sleep(for: .milliseconds(5)) } }
            })
        vm.resumeWaitingRun()
        try await Task.sleep(for: .milliseconds(30))
        #expect(vm.phase == .idle && center.pending == nil && asked.list == [["server"]], "asked for once")
        isConnected.value = true
        #expect(await waitUntil { center.pending?.request.call.id == "c1" })
        center.resolveCurrent(.allowOnce)
        #expect(await waitUntil { vm.phase == .idle })
        #expect(runs.value == 1 && vm.messages.last?.toolSteps.first?.result == sent)
    }

    @Test func aRunThatEndedWhileItsServerConnectedDoesNotGoOn() async throws {
        let url = try storeURL()
        let threadID = try seed(url, step: ToolStep(call: call, result: nil), status: .awaitingApproval, rounds: [])
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(models: [testModelWithTools()], chunks: ["It is sent."]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(storeURL: url))
        let thread = try context.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == threadID })).first
        let (isConnected, hasEnded) = (Flag(), Flag())
        func open() -> ChatViewModel {
            ChatViewModel(
                thread: thread, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
                connectTools: { _ in
                    Task {
                        while !isConnected.value { try? await Task.sleep(for: .milliseconds(5)) }
                        hasEnded.value = true
                    }
                })
        }
        let vm = open()
        for run in try storedRuns(context) { context.delete(run) }
        try context.save()
        isConnected.value = true
        #expect(await waitUntil { hasEnded.value })
        try await Task.sleep(for: .milliseconds(30))
        #expect(vm.phase == .idle && vm.messages.last?.toolSteps.first?.result == nil)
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
