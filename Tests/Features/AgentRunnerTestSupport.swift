import Foundation
import SwiftData
@testable import AnyRouter

/// A model that plays one step for each request it gets.
final class AgentStepScript: @unchecked Sendable {
    enum Step {
        case parts([ModelPart])
        /// Writes and then goes on until it is stopped, or until `endHanging`.
        case hang([ModelPart])
        case fail(String)

        static func text(_ text: String) -> Step { .parts([.text(text), .finish(reason: "stop")]) }
        static func call(_ name: String, _ arguments: String = "{}", id: String = "c1") -> Step {
            .parts([.toolCall(ToolCall(id: id, name: name, argumentsJSON: arguments)), .finish(reason: "tool_calls")])
        }
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var asked: [ModelRequest] = []
    private var hanging: [AsyncThrowingStream<ModelPart, Error>.Continuation] = []

    init(_ steps: [Step]) { self.steps = steps }

    var requests: [ModelRequest] { lock.withLock { asked } }

    func add(_ step: Step) { lock.withLock { steps.append(step) } }

    func endHanging() {
        let open = lock.withLock { () -> [AsyncThrowingStream<ModelPart, Error>.Continuation] in
            defer { hanging = [] }
            return hanging
        }
        for continuation in open { continuation.finish() }
    }

    func answer(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let step = lock.withLock { () -> Step in
            asked.append(request)
            return steps.isEmpty ? .text("Nothing more.") : steps.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            switch step {
            case .parts(let parts):
                for part in parts { continuation.yield(part) }
                continuation.finish()
            case .hang(let parts):
                for part in parts { continuation.yield(part) }
                lock.withLock { hanging.append(continuation) }
            case .fail(let message):
                continuation.finish(throwing: TestFailure(message: message))
            }
        }
    }
}

struct AgentStepProvider: ModelProvider {
    let source: ModelSource
    let models: [ModelDescriptor]
    let script: AgentStepScript

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        ScriptedModel(descriptor, traits: ModelTraits(maxToolRounds: 4)) { [script] in script.answer($0) }
    }
}

func agentTestModel(_ id: String, _ source: ModelSource, installed: Bool = true) -> ModelDescriptor {
    ModelDescriptor(
        id: id, source: source, displayName: id, contextLength: nil, capabilities: [.chat, .tools], sizeBytes: nil,
        isInstalled: installed)
}

/// Asks before each call and counts what ran.
struct AgentNoteTool: BuiltInTool {
    let sent: Counter
    let name = "send_note"
    let title = "Send note"
    let summary = "Sends a note."
    let description = "Sends a note."
    let schema: JSONSchema = #"{"type":"object"}"#
    let sideEffect = ToolSideEffect.external

    func run(_ arguments: JSONValue) async throws -> String { "sent \(sent.next())" }
}

/// Reads something from outside this device, without asking.
struct AgentPageTool: BuiltInTool {
    let sent: Counter
    let name: String
    var page = "A page."
    let title = "Page"
    let summary = ""
    let description = "Reads a page."
    let schema: JSONSchema = #"{"type":"object"}"#
    let needsNetwork = true

    func run(_ arguments: JSONValue) async throws -> String {
        _ = sent.next()
        return page
    }
}

/// What a runner asks the app for. Its closures keep this and not the rig: a run or a wake-up may go on after its test has
/// ended, and the rig is gone then.
@MainActor
final class AgentRigApp {
    let sent = Counter()
    var isOnline = true
    var isInForeground = true
    var whileChecking: () -> Void = {}
    var checkTime = Duration.zero
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var tools: ToolRegistry?
    private(set) var toolContexts: [ToolContext] = []

    func looksForConnection() async -> Bool {
        whileChecking()
        if checkTime > .zero { try? await Task.sleep(for: checkTime) }
        return isOnline
    }

    func missingTools(of names: [String]?, within time: Duration) async -> [String] {
        await tools?.missingTools(of: names, within: time) ?? []
    }

    func host(for context: ToolContext) -> AgentToolHost? {
        toolContexts.append(context)
        if let tools { return tools.makeHost(approver: context.approver ?? UnattendedApprover(), context: context) }
        let note: any BuiltInTool = AgentNoteTool(sent: sent)
        return AgentToolHost(builtIns: [note] + context.memoryTools, search: nil, mcp: nil, approver: context.approver)
    }
}

/// A store, a runner and a scripted model of every source, with a clock and a connection that a test moves.
@MainActor
final class AgentRig {
    let script: AgentStepScript
    let context: ModelContext
    let store: AgentStore
    let models: ModelStore
    let settings = AppSettings(defaults: testDefaults())
    let registry = ModelRegistry()
    let approvals = ToolApprovalCenter()
    let app = AgentRigApp()
    private(set) var runner: AgentRunner!

    var sent: Counter { app.sent }
    var isOnline: Bool {
        get { app.isOnline }
        set { app.isOnline = newValue }
    }
    var isInForeground: Bool {
        get { app.isInForeground }
        set { app.isInForeground = newValue }
    }
    /// Called each time a run looks for the connection, which is the first thing it waits for.
    var whileChecking: () -> Void {
        get { app.whileChecking }
        set { app.whileChecking = newValue }
    }
    /// How long that look takes.
    var checkTime: Duration {
        get { app.checkTime }
        set { app.checkTime = newValue }
    }
    var now: Date {
        get { app.now }
        set { app.now = newValue }
    }
    /// What each reply asked its tools with.
    var toolContexts: [ToolContext] { app.toolContexts }
    /// The app's own list of tools, for the tests that need its rules. Without it there is `send_note`.
    var tools: ToolRegistry? {
        get { app.tools }
        set { app.tools = newValue }
    }

    init(_ steps: [AgentStepScript.Step] = [], server: AgentServerDouble? = nil) async throws {
        script = AgentStepScript(steps)
        context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        if let server {
            let api = server.makeAPI()
            store = AgentStore(
                client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { server.session() }),
                tokens: FakeTokens("sk-ar-test"), hints: testDefaults(), context: context)
            store.isSignedIn = { true }
        } else {
            store = AgentStore(hints: testDefaults(), context: context)
        }
        for (source, id) in [(ModelSource.apple, "apple/foundation"), (.anyrouter, "anyrouter/auto"), (.gguf, "gguf/small")] {
            registry.register(AgentStepProvider(source: source, models: [agentTestModel(id, source)], script: script))
        }
        store.clock = { [app] in app.now }
        models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        settings.cloudSharingAccepted = true
        runner = AgentRunner(
            store: store, registry: registry, settings: settings, models: models,
            toolHost: { [app] in app.host(for: $0) },
            missingTools: { [app] in await app.missingTools(of: $0, within: $1) },
            isOnline: { [app] in await app.looksForConnection() },
            isInForeground: { [app] in app.isInForeground }, now: { [app] in app.now })
    }

    /// The registry of the app with `builtIns`, and a tool server that nothing has connected yet.
    func useTools(_ builtIns: [any BuiltInTool], server: URL? = nil) throws {
        let defaults = testDefaults()
        let integrations = IntegrationsStore(
            defaults: defaults, credentials: FakeCredentialStore(), anyRouterToken: { nil }, session: MCPStubProtocol.session())
        if let server { try integrations.addServer(name: "Status", urlString: server.absoluteString, token: "") }
        tools = ToolRegistry(integrations: integrations, builtIns: builtIns, defaults: defaults)
    }

    @discardableResult
    func makeAgent(_ change: (inout AgentDraft) -> Void = { _ in }) throws -> AgentInstanceRecord {
        var draft = AgentDraft()
        draft.name = "Bot"
        draft.setup.goal = "Sum up the news"
        change(&draft)
        return try store.create(draft, now: now)
    }

    /// Due one hour from now, and each hour after it.
    @discardableResult
    func addHourlySchedule(to agent: AgentInstanceRecord) throws -> AgentScheduleRecord {
        var draft = AgentScheduleDraft()
        draft.prompt = "Look for news"
        draft.rule = .interval(minutes: 60)
        draft.timeZoneID = "UTC"
        return try store.addSchedule(draft, for: agent.id, now: now)
    }

    /// The agent's chat as its screen opens it.
    func openChat(of agent: AgentInstanceRecord) throws -> ChatViewModel {
        chat(for: store.thread(try store.openThread(for: agent.id)), approver: approvals)
    }

    func chat(for thread: ThreadRecord?, approver: any ToolApproving) -> ChatViewModel {
        ChatViewModel(
            thread: thread, context: context, registry: registry, settings: settings, models: models,
            toolHost: { [app] in app.host(for: $0) },
            approver: approver, agents: store)
    }

    func chatMessages(of agent: AgentInstanceRecord) throws -> [MessageRecord] {
        let thread = store.thread(try store.openThread(for: agent.id))
        return (thread?.messages ?? []).sorted { $0.createdAt < $1.createdAt }
    }
}
