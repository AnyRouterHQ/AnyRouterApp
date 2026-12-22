import AppIntents
import Foundation

struct AgentEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Agent")
    static let defaultQuery = AgentEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AgentEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AgentEntity] {
        await Self.all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AgentEntity] {
        await Self.all()
    }

    @MainActor
    private static func all() -> [AgentEntity] { all(in: AppState.shared.agents, isShown: AgentsEntry.isShown) }

    @MainActor
    static func all(in store: AgentStore, isShown: Bool) -> [AgentEntity] {
        guard isShown else { return [] }
        return store.agents.filter { store.accountBlock($0.id) == nil }.map { AgentEntity(id: $0.id, name: $0.name) }
    }
}

struct RunAgentIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Agent"
    static let description = IntentDescription("Start a run of one of your agents and get its answer back, without opening the app.")
    /// A literal, because Xcode reads it when it builds. It follows `AgentsEntry.isReleased`.
    static let isDiscoverable = false
    /// The answer may hold what the agent remembers, so nobody reads it from a locked device.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Agent")
    var agent: AgentEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$agent)")
    }

    init() {}

    init(agent: AgentEntity) {
        self.agent = agent
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let state = AppState.shared
        let answer = try await AgentShortcut(store: state.agents, runner: state.agentRunner).run(agent.id)
        return .result(value: answer)
    }
}

/// Why the action has no answer. A Shortcut shows the message as it is.
struct AgentShortcutError: Error, Equatable, LocalizedError, CustomLocalizedStringResourceConvertible {
    let message: String

    var errorDescription: String? { message }
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: message) }
}

/// What "Run Agent" does: the same run as "Run Now", and its answer when that comes in time.
@MainActor
struct AgentShortcut {
    let store: AgentStore
    let runner: AgentRunner?
    var isShown = AgentsEntry.isShown
    /// iOS ends an action after 30 seconds, and getting ready counts too. A run that has started goes on in the time the app has
    /// left, and its answer is in the chat.
    var patience = Duration.seconds(25)

    static let notReadyInTime = "The agent could not start in time. Open AnyRouter and try again."

    @MainActor
    private final class Start {
        var result: Result<String, any Error>?
    }

    func run(_ id: String) async throws -> String {
        let deadline = ContinuousClock.now + patience
        guard isShown, let runner else { throw failure(AgentStoreError.cannotRunYet) }
        let start = Start()
        let starting = Task {
            do {
                start.result = .success(try await runner.start(id).runID)
            } catch {
                start.result = .failure(error)
            }
        }
        while start.result == nil, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let result = start.result else {
            // It must not begin after the action said that it did not.
            starting.cancel()
            throw AgentShortcutError(message: Self.notReadyInTime)
        }
        let runID: String
        switch result {
        case .success(let id): runID = id
        case .failure(let error): throw failure(error)
        }
        while store.run(runID)?.status == .running, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let run = store.run(runID) else { throw failure(AgentStoreError.notFound) }
        switch run.status {
        case .running: return "The agent is still working. Its answer will be in its chat."
        case .waitingApproval: throw failure(AgentStoreError.waitsForAnswer)
        case .done: return store.answer(of: run) ?? ""
        case .failed: throw AgentShortcutError(message: AgentRunTextLogic.explanation(run.failure ?? .other))
        case .cancelled: throw AgentShortcutError(message: "The run was stopped.")
        }
    }

    private func failure(_ error: any Error) -> AgentShortcutError { AgentShortcutError(message: error.localizedDescription) }
}
