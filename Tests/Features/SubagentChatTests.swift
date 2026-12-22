import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private final class ScriptedRounds: ChatModel, @unchecked Sendable {
    let descriptor = testModel()
    private let lock = NSLock()
    private var scripts: [[ModelPart]]

    init(_ scripts: [[ModelPart]]) { self.scripts = scripts }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let events = lock.withLock { scripts.isEmpty ? [ModelPart.finish(reason: "stop")] : scripts.removeFirst() }
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

private final class DelegatingEngine: ModelProvider, ChatModel, @unchecked Sendable {
    let source: ModelSource
    let model: ModelDescriptor
    let parent: ScriptedRounds
    let child: ScriptedRounds
    private let lock = NSLock()
    private var offered: [[String]] = []
    private var children: [(messages: [String], prompt: String?, tools: [String])] = []
    private var delegated: Set<String> = []

    init(model: ModelDescriptor, parent: ScriptedRounds, child: ScriptedRounds = ScriptedRounds([])) {
        source = model.source
        self.model = model
        self.parent = parent
        self.child = child
    }

    var parentTools: [[String]] { lock.withLock { offered } }
    var childRequests: [(messages: [String], prompt: String?, tools: [String])] { lock.withLock { children } }

    var descriptor: ModelDescriptor { model }

    var traits: ModelTraits { ModelTraits(maxToolRounds: 8, runsSubagents: true) }

    func availableModels() async throws -> [ModelDescriptor] { [model] }

    func model(for descriptor: ModelDescriptor) -> any ChatModel { self }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let first = request.runRounds.isEmpty
        if let task = request.prompt.messages.first?.content, lock.withLock({ delegated.contains(task) }) {
            if first {
                lock.withLock { children.append((request.prompt.messages.map(\.content), request.prompt.system, request.tools.map(\.name))) }
            }
            return child.stream(request)
        }
        if first { lock.withLock { offered.append(request.tools.map(\.name)) } }
        let parts = parent.stream(request)
        return AsyncThrowingStream { continuation in
            let feed = Task {
                do {
                    for try await part in parts {
                        if case .toolCall(let call) = part, call.name == SubagentLogic.toolName,
                            let task = SubagentLogic.message(from: call.argumentsJSON) {
                            _ = lock.withLock { delegated.insert(task) }
                        }
                        continuation.yield(part)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in feed.cancel() }
        }
    }
}

/// `web_search` without a network.
private struct FakeSearch: BuiltInTool {
    let name = WebSearchBinding.name
    let title = "Search"
    let summary = "Searches."
    let description = "Searches."
    let schema: JSONSchema = #"{"type":"object"}"#
    var sideEffect = ToolSideEffect.read

    func run(_ arguments: JSONValue) async throws -> String { "two results" }
}

/// Allows every call and counts them.
private struct AllowingApprover: ToolApproving {
    let asked: Counter

    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        _ = asked.next()
        return .allowOnce
    }
}

private func toolModel(_ id: String, _ source: ModelSource) -> ModelDescriptor {
    var model = testModel(id: id, source: source)
    model.capabilities.insert(.tools)
    return model
}

@MainActor
private func chat(
    _ engine: DelegatingEngine, search: Bool = true, searchAsks: Bool = false, subagents: Bool = true,
    approver: (any ToolApproving)? = nil, isLeft: Bool = false
) async throws -> ChatViewModel {
    let registry = ModelRegistry()
    registry.register(engine)
    let models = ModelStore(registry: registry, defaults: testDefaults())
    await models.refresh()
    let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
    let web: [any BuiltInTool] = search ? [FakeSearch(sideEffect: searchAsks ? .external : .read)] : []
    let vm = ChatViewModel(
        thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
        toolHost: { toolContext in AgentToolHost(builtIns: toolContext.memoryTools + web, search: nil, mcp: nil, approver: toolContext.approver) },
        approver: approver)
    if !subagents { vm.subagentsEnabled = { false } }
    vm.input = "How do Swift actors work?"
    let reply = vm.send()
    if isLeft { vm.leave() }
    await reply?.value
    return vm
}

private let delegation = ToolCall(
    id: "d1", name: SubagentLogic.toolName, argumentsJSON: #"{"task":"Find how Swift actors handle calls.","title":"Actors"}"#)

@MainActor
struct SubagentChatTests {
    @Test func aCloudReplyShowsTheSubagentsStepsAsOneRowAndCountsWhatItSpent() async throws {
        let model = toolModel("anyrouter/test", .anyrouter)
        let child = ScriptedRounds([
            [.toolCall(ToolCall(id: "s1", name: WebSearchBinding.name, argumentsJSON: #"{"query":"actors"}"#)),
             .usage(Usage(input: 100, output: 10)), .finish(reason: "tool_calls")],
            [.toolCall(ToolCall(id: "s2", name: WebSearchBinding.name, argumentsJSON: #"{"query":"actor isolation"}"#)),
             .usage(Usage(input: 200, output: 20)), .finish(reason: "tool_calls")],
            [.text("Actors run one call at a time."), .usage(Usage(input: 300, output: 30)),
             .metadata(ResponseMetadata(costUSD: Decimal(string: "0.002"))), .finish(reason: "stop")],
        ])
        let parent = ScriptedRounds([
            [.toolCall(delegation), .usage(Usage(input: 1_000, output: 50)), .finish(reason: "tool_calls")],
            [.text("They take one call at a time."), .usage(Usage(input: 1_200, output: 40)),
             .metadata(ResponseMetadata(costUSD: Decimal(string: "0.010"))), .finish(reason: "stop")],
        ])
        let engine = DelegatingEngine(model: model, parent: parent, child: child)
        let vm = try await chat(engine)

        #expect(engine.parentTools.first?.contains(SubagentLogic.toolName) == true)
        let request = try #require(engine.childRequests.first)
        #expect(engine.childRequests.count == 1)
        #expect(request.messages == ["Find how Swift actors handle calls."], "the task only, not the chat")
        #expect(request.prompt == SubagentLogic.instructions)
        #expect(request.tools == [WebSearchBinding.name], "no notes, memory or other write tool")

        let reply = try #require(vm.messages.last)
        #expect(reply.content == "They take one call at a time.")
        let step = try #require(reply.toolSteps.first)
        #expect(reply.toolSteps.count == 1, "the subagent's calls are not rows of their own")
        #expect(step.result?.text == "Actors run one call at a time.")
        #expect(step.children?.map(\.id) == ["s1", "s2"])
        #expect(step.children?.allSatisfy { $0.result?.text == "two results" } == true)
        let subagent = try #require(SubagentLogic.make(step))
        #expect(SubagentLogic.heading(subagent) == "Subagent · Actors · 2 steps")
        #expect(ReplyParts.make(reasoning: nil, steps: reply.toolSteps, content: reply.content, isStreaming: false).map(\.id)
            == ["subagent-d1", "text"])

        let metadata = try #require(reply.metadata)
        #expect(metadata.costUSD == Decimal(string: "0.012"))
        #expect(metadata.promptTokens == 2_200 && metadata.completionTokens == 90, "the reply's own tokens")
        #expect(metadata.subagentPromptTokens == 600 && metadata.subagentCompletionTokens == 60)
        #expect((metadata.toolMs ?? 0) >= 0)
    }

    /// No screen shows its question after the user left the chat, so the answer is no and nobody is asked.
    @Test(arguments: [false, true])
    func aSubagentsCallThatAsksIsRefusedWhileItsChatIsLeft(isLeft: Bool) async throws {
        let child = ScriptedRounds([
            [.toolCall(ToolCall(id: "s1", name: WebSearchBinding.name, argumentsJSON: #"{"query":"actors"}"#)),
             .finish(reason: "tool_calls")],
            [.text("Done."), .finish(reason: "stop")],
        ])
        let parent = ScriptedRounds([
            [.toolCall(delegation), .finish(reason: "tool_calls")],
            [.text("They take one call at a time."), .finish(reason: "stop")],
        ])
        let engine = DelegatingEngine(model: toolModel("anyrouter/test", .anyrouter), parent: parent, child: child)
        let asked = Counter()
        let vm = try await chat(engine, searchAsks: true, approver: AllowingApprover(asked: asked), isLeft: isLeft)

        let step = try #require(vm.messages.last?.toolSteps.first?.children?.first)
        #expect(step.result?.text == (isLeft ? ToolResult.deniedText : "two results"))
        #expect(asked.next() == (isLeft ? 1 : 2), "asked once on the screen, never without one")
        #expect(vm.messages.last?.content == "They take one call at a time.")
    }

    /// Device engines never spawn subagents, even one that could.
    @Test func aDeviceChatIsNeverOfferedTheSubagent() async throws {
        let engine = DelegatingEngine(model: toolModel("gguf/test/model.gguf", .gguf), parent: ScriptedRounds([[.text("Hi."), .finish(reason: "stop")]]))
        _ = try await chat(engine)
        let offered = try #require(engine.parentTools.first)
        #expect(offered.contains(WebSearchBinding.name))
        #expect(!offered.contains(SubagentLogic.toolName))
        #expect(engine.childRequests.isEmpty)
    }

    /// The Subagents switch off in Settings: the cloud model works alone, with its web tools still there.
    @Test func theSettingsSwitchOffKeepsTheSubagentAway() async throws {
        let engine = DelegatingEngine(model: toolModel("anyrouter/test", .anyrouter), parent: ScriptedRounds([[.text("Hi."), .finish(reason: "stop")]]))
        _ = try await chat(engine, subagents: false)
        let offered = try #require(engine.parentTools.first)
        #expect(offered.contains(WebSearchBinding.name))
        #expect(!offered.contains(SubagentLogic.toolName))
    }

    /// Without web search or the page reader (off, or offline) a subagent could not research, so it is not offered.
    @Test func aCloudChatWithoutAWebToolIsNotOfferedTheSubagent() async throws {
        let engine = DelegatingEngine(model: toolModel("anyrouter/test", .anyrouter), parent: ScriptedRounds([[.text("Hi."), .finish(reason: "stop")]]))
        _ = try await chat(engine, search: false)
        let offered = try #require(engine.parentTools.first)
        #expect(offered.contains(NotesLogic.name))
        #expect(!offered.contains(SubagentLogic.toolName))
    }
}
