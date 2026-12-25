import Foundation
import SwiftData
import UIKit

/// Nobody is there to answer. The run stops where it asks (`ChatViewModel.isUnattended`), so this only waits for that.
struct UnattendedApprover: ToolApproving {
    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3_600)) }
        return .deny
    }
}

/// The time that iOS leaves an app after the user goes away, about half a minute, so a run can still finish. Before it is
/// over, `whenOver` takes a run back that did not.
@MainActor
final class AgentRunTime {
    typealias Over = @MainActor @Sendable () -> Void

    private var id = UIBackgroundTaskIdentifier.invalid
    private let finish: @MainActor (UIBackgroundTaskIdentifier) -> Void

    init(
        begin: @MainActor (@escaping Over) -> UIBackgroundTaskIdentifier = { over in
            UIApplication.shared.beginBackgroundTask(withName: "Agent run") { over() }
        },
        finish: @escaping @MainActor (UIBackgroundTaskIdentifier) -> Void = { UIApplication.shared.endBackgroundTask($0) },
        whenOver: @escaping @MainActor () -> Void
    ) {
        self.finish = finish
        id = begin { [weak self] in
            whenOver()
            Task { [weak self] in
                // A moment for the run to end. iOS closes an app that keeps its background task much longer.
                try? await Task.sleep(for: .seconds(1))
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        finish(id)
        id = .invalid
    }
}

/// The one path for a run that nobody is typing in: it writes into the agent's chat with the chat's own loop, so its tools,
/// limits, compaction and waiting approvals work as they do there. `ChannelRunner` starts the work of a channel with its parts.
@MainActor
final class AgentRunner {
    enum Place: Equatable, Sendable {
        case app
        /// About 30 seconds that iOS gives now and then.
        case refresh
        /// Minutes, mostly while the device charges.
        case processing

        var isBackground: Bool { self != .app }
    }

    /// A run that has started. `task` ends when it is done, or waits for the user.
    struct Work: Sendable {
        let runID: String
        let task: Task<Void, Never>
    }

    /// What a run asks in its chat, and whose words they are.
    enum Question: Equatable, Sendable {
        /// The app's own words.
        case automatic(String)
        case typed(String)
        /// A model wrote them, so an address in them is not the user's.
        case offered(String)

        var text: String {
            switch self {
            case .automatic(let text), .typed(let text), .offered(let text): text
            }
        }
    }

    private struct Ready {
        let model: ModelDescriptor
        let isOnline: Bool
    }

    private struct Going {
        var isLocal: Bool
        var cut: AgentRunCut
    }

    let store: AgentStore
    let registry: ModelRegistry
    let settings: AppSettings
    let models: ModelStore
    let toolHost: @MainActor (ToolContext) -> (any ToolHost)?
    let skipsToolsOffline: @MainActor (ToolContext) -> Bool
    private let missingTools: @MainActor ([String]?, Duration) async -> [String]
    let isOnline: @MainActor () async -> Bool
    let isInForeground: @MainActor () -> Bool
    let now: () -> Date
    /// Agents and tasks between the first check of a run and its first word, when the chat does not show it as busy yet.
    private var starting: Set<String> = []
    private var pass: Task<Bool, Never>?
    /// The runs that are writing, by id.
    private var going: [String: Going] = [:]
    /// The run of the pass that is going.
    private var passRunID: String?
    private(set) var isExpired = false
    /// The model at work on an agent's memory.
    private var tidying: Task<String?, Never>?
    /// When a slot that is held was last looked at, by schedule.
    private var heldTries: [String: Date] = [:]
    /// When a tidy last began for an agent. Kept for the ones that failed, so they do not begin again with every pass.
    private var tidyTries: [String: Date] = [:]

    init(
        store: AgentStore, registry: ModelRegistry, settings: AppSettings, models: ModelStore,
        toolHost: @escaping @MainActor (ToolContext) -> (any ToolHost)?,
        skipsToolsOffline: @escaping @MainActor (ToolContext) -> Bool = { _ in false },
        missingTools: @escaping @MainActor ([String]?, Duration) async -> [String] = { _, _ in [] },
        isOnline: @escaping @MainActor () async -> Bool,
        isInForeground: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState != .background },
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.registry = registry
        self.settings = settings
        self.models = models
        self.toolHost = toolHost
        self.skipsToolsOffline = skipsToolsOffline
        self.missingTools = missingTools
        self.isOnline = isOnline
        self.isInForeground = isInForeground
        self.now = now
    }

    // MARK: - Started by the user

    /// Returns when the run has started, and throws why it cannot.
    @discardableResult
    func start(_ id: String) async throws -> Work {
        guard starting.insert(id).inserted else { throw AgentStoreError.busy }
        defer { starting.remove(id) }
        let checked = try await ready(id) { self.store.occupation(of: id) }
        let run = AgentInstanceRun(agentID: id, trigger: .manual, now: now())
        return try begin(run, asking: .automatic(AgentRunnerLogic.manualPrompt), model: checked.model, online: checked.isOnline, in: .app)
    }

    /// Throws why the agent cannot work now. `occupation` looks at the chat that it would write in.
    private func ready(_ id: String, unless occupation: @MainActor () -> AgentStoreError?) async throws -> Ready {
        let online = await isOnline()
        await loadModels()
        let missing = await waitForTools(of: id, online: online)
        // The waits above gave everything time to change, so the checks come after them, right before the first word.
        try Task.checkCancellation()
        let agent = try store.owned(id)
        if let block = store.accountBlock(id) { throw block }
        guard agent.status == .active else { throw AgentStoreError.paused }
        store.settleRuns(now: now())
        if let reason = occupation() { throw reason }
        let model: ModelDescriptor
        switch pick(for: agent, online: online, inBackground: !isInForeground()) {
        case .success(let found): model = found
        case .failure(let block): throw AgentStoreError.model(block)
        }
        if !missing.isEmpty { throw AgentStoreError.toolsMissing(missing) }
        if let limit = store.reachedLimit(of: agent, now: now()) { throw AgentStoreError.dailyLimit(limit) }
        return Ready(model: model, isOnline: online)
    }

    // MARK: - Tasks

    /// Makes the task and starts its first run. A task that cannot start is not made. Tasks of one agent can go on side by side,
    /// and its own chat stays free.
    @discardableResult
    func startTask(_ order: AgentTaskOrder) async throws -> (task: AgentTaskRecord, work: Work) {
        var order = order
        order.text = order.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !order.text.isEmpty else { throw AgentStoreError.promptMissing }
        let checked = try await ready(order.agentID) { nil }
        let (task, thread) = try store.addAgentTask(order, now: now())
        do {
            let question = order.startedByMessageID == nil ? Question.typed(order.text) : .offered(order.text)
            return (task, try takeTurn(question, of: task, in: thread, checked))
        } catch {
            try? store.deleteAgentTask(task.id, now: now())
            throw error
        }
    }

    /// The next turn of a task: what the user writes to it, or `AgentTaskLogic.continuePrompt`.
    @discardableResult
    func goOn(withTask id: String, asking question: Question) async throws -> Work {
        guard !question.text.isEmpty else { throw AgentStoreError.promptMissing }
        guard starting.insert(id).inserted else { throw AgentStoreError.busy }
        defer { starting.remove(id) }
        guard let agentID = store.agentTask(id)?.agentID else { throw AgentStoreError.notFound }
        let checked = try await ready(agentID) { self.store.occupation(ofTask: id) }
        guard let task = store.agentTask(id), let thread = store.chat(ofAgentTask: id) else { throw AgentStoreError.notFound }
        return try takeTurn(question, of: task, in: thread, checked)
    }

    private func takeTurn(_ question: Question, of task: AgentTaskRecord, in thread: ThreadRecord, _ ready: Ready) throws -> Work {
        try store.prepareTurn(of: task, in: thread, now: now())
        let run = AgentInstanceRun(agentID: task.agentID, trigger: .manual, now: now())
        run.agentTaskID = task.id
        return try begin(run, asking: question, model: ready.model, online: ready.isOnline, in: .app, thread: thread)
    }

    // MARK: - Schedules

    /// Runs what is due, one after the other. True when something was. A second call while one is going waits for that one.
    @discardableResult
    func runDue(in place: Place) async -> Bool {
        if let pass { return await pass.value }
        let task = Task { await self.goThroughDueRuns(in: place) }
        pass = task
        let hadWork = await task.value
        pass = nil
        return hadWork
    }

    /// The background time is over.
    func expire() {
        isExpired = true
        tidying?.cancel()
        if let id = passRunID, let run = going[id] { store.cutShort(id, run.cut) }
    }

    /// The user left the app. A downloaded model may not go on without it.
    func appLeft() {
        guard !isInForeground() else { return }
        for (id, run) in going where run.isLocal { store.cutShort(id, run.cut) }
    }

    /// Calls `appLeft` from now on.
    func watchApp(through center: NotificationCenter = .default) {
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appLeft() }
        }
    }

    /// Asked again before each step, because a pass that began in the open app goes on when the user leaves. What is still
    /// due then waits for the time that iOS gives.
    private func mayGoOn(in place: Place) -> Bool { !isExpired && (place.isBackground || isInForeground()) }

    private func goThroughDueRuns(in place: Place) async -> Bool {
        isExpired = false
        recordHeldSlots()
        store.settleRuns(now: now())
        var tried: Set<String> = []
        while mayGoOn(in: place), let due = store.dueRuns(at: now()).first(where: { !tried.contains($0.scheduleID) && !rests($0) }) {
            tried.insert(due.scheduleID)
            guard let work = await start(due, in: place) else { continue }
            passRunID = work.runID
            await work.task.value
            passRunID = nil
        }
        let hasTidied = await tidyMemories(in: place)
        return !tried.isEmpty || hasTidied
    }

    /// What is missing on this device does not come back within seconds, and looking for it asks the tool servers.
    private func rests(_ due: AgentDueRun) -> Bool {
        guard store.isHeld(due), let last = heldTries[due.scheduleID] else { return false }
        return now().timeIntervalSince(last) < AgentWakeLogic.retryAfter
    }

    private func recordHeldSlots() {
        for (due, failure) in store.heldSlotsThatAreOver(at: now()) { fail(due, failure) }
    }

    private func hold(_ due: AgentDueRun, missing tools: [String] = []) {
        heldTries[due.scheduleID] = now()
        try? store.hold(due, missing: tools)
    }

    /// Nil when the slot does not run now: it waits for a better moment, or is used up without a run.
    private func start(_ due: AgentDueRun, in place: Place) async -> Work? {
        // A run that did not fit into a short background task once does not fit the next time either.
        if place == .refresh, store.reserved(for: due) != nil { return nil }
        guard store.occupation(of: due.agentID) == nil, starting.insert(due.agentID).inserted else { return nil }
        defer { starting.remove(due.agentID) }
        // The run before this one may have taken long enough for the next slot to come.
        recordHeldSlots()
        guard store.dueRuns(at: now()).contains(due) else { return nil }
        let online = await isOnline()
        await loadModels()
        let missing = await waitForTools(of: due.agentID, online: online)
        guard let agent = store.agent(due.agentID) else { return nil }
        let model: ModelDescriptor
        let isInBackground = place.isBackground || !isInForeground()
        switch pick(for: agent, online: online, inBackground: isInBackground) {
        case .success(let found): model = found
        case .failure(let block):
            if block.dueRun(inBackground: isInBackground) == .isHeld { hold(due) }
            return nil
        }
        if !missing.isEmpty {
            // Without a connection nobody could tell that they are gone, so the slot waits.
            if online { hold(due, missing: missing) }
            return nil
        }
        if store.reachedLimit(of: agent, now: now()) != nil {
            fail(due, .dailyLimit)
            return nil
        }
        var run = store.reserved(for: due) ?? makeRun(for: due)
        run.modelRef = model.id
        if !run.isOnServer {
            let claim = online ? await store.claim(run.start, of: due.agentID, now: now()) : .unknown
            switch claim {
            case .claimed, .unknown: break
            case .later: return nil
            case .taken, .paused:
                try? store.skip(due, now: now())
                return nil
            case .overLimit:
                fail(due, .dailyLimit)
                return nil
            }
            guard store.agent(due.agentID) != nil else { return nil }
            try? store.reserve(run, isOnServer: claim == .claimed)
        }
        guard mayGoOn(in: place), store.occupation(of: due.agentID) == nil, store.dueRuns(at: now()).contains(due),
            let kept = store.reserved(for: due)
        else { return nil }
        run = kept
        // The bot wrote a follow-up, so an address in it is not one the user gave.
        let question: Question = AgentFollowUpLogic.isFollowUp(due.scheduleID) ? .offered(due.prompt) : .automatic(due.prompt)
        do {
            return try begin(run, asking: question, model: model, online: online, in: place)
        } catch {
            fail(due, .other)
            return nil
        }
    }

    private func makeRun(for due: AgentDueRun) -> AgentInstanceRun {
        let run = AgentInstanceRun(agentID: due.agentID, trigger: .schedule, scheduleID: due.scheduleID, dueAt: due.slot, now: now())
        sign(run)
        return run
    }

    private func fail(_ due: AgentDueRun, _ failure: AgentRunFailure) {
        try? store.fail(store.reserved(for: due) ?? makeRun(for: due), failure, now: now())
    }

    // MARK: - Memory

    /// After the due runs of a pass, when there is time left. True when an agent's memory was gone through to the end.
    private func tidyMemories(in place: Place) async -> Bool {
        // The half minute of a refresh belongs to the runs.
        guard place != .refresh else { return false }
        var hasTidied = false
        for id in store.agents.map(\.id) where mayGoOn(in: place) {
            if let last = tidyTries[id], now().timeIntervalSince(last) < AgentTidyLogic.interval { continue }
            guard let agent = store.agent(id), store.mayTidy(agent, now: now()) else { continue }
            tidyTries[id] = now()
            if await tidy(id, in: place) { hasTidied = true }
        }
        return hasTidied
    }

    /// Always with Apple's model on this device: nobody asked for it, so it costs nothing and sends nothing.
    private func tidy(_ id: String, in place: Place) async -> Bool {
        await loadModels()
        let conditions = AgentRunConditions(
            isOnline: false, isSignedIn: false, isCloudAllowed: false, isAppleCloudAllowed: false,
            isInBackground: place.isBackground)
        guard case .success(let model) = AgentRunnerLogic.model(
            for: AgentConfig(), modelRef: AppleFoundationEngine.modelID, in: models.models, conditions: conditions)
        else { return false }
        // Loading the models gave everything time to change.
        guard let agent = store.agent(id), store.mayTidy(agent, now: now()) else { return false }
        let read = AgentTidyLogic.selected(from: store.tidyNotes(of: id))
        let (chat, request) = (registry.model(for: model), AgentTidyLogic.request(for: read))
        let work = Task { try? await withDeadline(120) { try await chat.text(for: request) } }
        tidying = work
        let answer = await work.value
        tidying = nil
        guard !isExpired, let answer, let changes = AgentTidyLogic.changes(in: answer, to: read) else { return false }
        return (try? store.tidy(id, changes, read: read, now: now())) == true
    }

    // MARK: - One run

    func sign(_ run: AgentInstanceRun) {
        run.deviceID = store.deviceID
        run.deviceName = AgentLimits.clip(UIDevice.current.name, to: AgentLimits.deviceNameLength)
    }

    func loadModels() async {
        if !models.hasLoaded { await models.refresh() }
    }

    /// After a cold launch the tool servers are not connected yet. A run without the tools that the user chose for the agent would
    /// do something else than it was asked.
    func waitForTools(of id: String, online: Bool) async -> [String] {
        guard let setup = store.agent(id)?.setup else { return [] }
        return await missingTools(setup.toolNames, online ? .seconds(10) : .zero)
    }

    func pick(
        for agent: AgentInstanceRecord, online: Bool, inBackground: Bool
    ) -> Result<ModelDescriptor, AgentModelBlock> {
        AgentRunnerLogic.model(
            for: agent.setup, modelRef: agent.modelRef, in: models.models,
            conditions: AgentRunConditions(
                isOnline: online, isSignedIn: store.isSignedIn(), isCloudAllowed: settings.cloudSharingAccepted,
                isAppleCloudAllowed: settings.appleCloudAccepted, isInBackground: inBackground))
    }

    /// Asks in the agent's chat, or in the one of a task, with nothing awaited, so nobody else can write there first.
    private func begin(
        _ run: AgentInstanceRun, asking prompt: Question, model: ModelDescriptor, online: Bool, in place: Place,
        thread taskChat: ThreadRecord? = nil
    ) throws -> Work {
        if let block = store.accountBlock(run.agentID) { throw block }
        let threadID = try taskChat?.id ?? store.openThread(for: run.agentID, now: now())
        guard let context = store.context, let thread = store.thread(threadID) else { throw AgentStoreError.notFound }
        // The chat keeps the model the user chose for it, also when this run needs the fallback.
        let chosenModelID = thread.modelID
        thread.modelID = model.id
        let chat = ChatViewModel(
            thread: thread, context: context, registry: registry, settings: settings, models: models, toolHost: toolHost,
            approver: UnattendedApprover(), isOnline: { online }, skipsToolsOffline: skipsToolsOffline, agents: store)
        chat.isUnattended = true
        chat.isScheduledRun = run.trigger == .schedule
        chat.isForeground = false
        chat.subagentsEnabled = { false }
        if case .offered(let text) = prompt { chat.fillOffered(text) } else { chat.input = prompt.text }
        let sent = chat.send()
        thread.modelID = chosenModelID
        guard sent != nil, let asked = ChatViewModel.newestQuestion(in: thread),
            let reply = chat.messages.last(where: { $0.role == .assistant })?.id
        else { throw AgentStoreError.couldNotStart(chat.errorMessage ?? "Try again.") }
        if case .typed = prompt { asked.authorship = .typed }
        let cut = AgentRunCut(question: asked.id, lastRunAt: run.scheduleID.flatMap(store.schedule)?.lastRunAt)
        run.modelRef = model.id
        if run.deviceID == nil { sign(run) }
        do {
            try store.begin(run, writing: reply, now: now())
        } catch {
            chat.stop()
            throw error
        }
        let runID = run.id
        going[runID] = Going(isLocal: AgentRunnerLogic.isLocal(model.id), cut: cut)
        // The time that iOS gives a background task has its own end, which `expire` hears of.
        let time = place.isBackground ? nil : AgentRunTime(whenOver: { [weak store] in store?.cutShort(runID, cut) })
        let task = Task {
            defer {
                time?.end()
                self.going[runID] = nil
            }
            await chat.finishReplying()
            // A second try after a chat that was too long writes the model into the chat again.
            if let thread = self.store.thread(threadID), thread.modelID == model.id, thread.modelID != chosenModelID {
                thread.modelID = chosenModelID
            }
        }
        return Work(runID: runID, task: task)
    }
}
