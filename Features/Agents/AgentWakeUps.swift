import Foundation

@MainActor
protocol AgentNotifying: AnyObject {
    /// iOS asks the user once. A later call answers without a prompt.
    func requestPermission() async
    func show(_ note: AgentNote)
    /// `planned` have not been shown yet, `shown` are in Notification Center. An id that is not there is ignored.
    func remove(planned: Set<String>, shown: Set<String>)
}

@MainActor
protocol AgentWakeScheduling: AnyObject {
    /// Asks iOS for background time not before `date`. Nil takes the request back. With `needsNetwork` it is no use without a
    /// connection.
    func wake(at date: Date?, needsNetwork: Bool)
}

/// Gets due runs started: while the app is open, in the background time that iOS gives, and with a notification for the user
/// when iOS gives none.
@MainActor
final class AgentWakeUps {
    private let store: AgentStore
    private let runner: AgentRunner
    private let models: ModelStore
    private let notifier: any AgentNotifying
    private let scheduler: any AgentWakeScheduling
    private let now: () -> Date
    private var plan: AgentWakePlan?
    /// Every note this process may have to take back, also after its schedule or agent is deleted.
    private var knownIDs: Set<String> = []
    private var isReplanning = false

    init(
        store: AgentStore, runner: AgentRunner, models: ModelStore, notifier: any AgentNotifying,
        scheduler: any AgentWakeScheduling, now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.runner = runner
        self.models = models
        self.notifier = notifier
        self.scheduler = scheduler
        self.now = now
        store.onChange = { [weak self] in self?.replanSoon() }
        store.onScheduleTurnedOn = { [weak self] in self?.askToNotify() }
    }

    // MARK: - What iOS is asked for

    /// Several changes in a row count once, and a change at launch does not hold up the first frame.
    private func replanSoon() {
        guard !isReplanning else { return }
        isReplanning = true
        Task {
            isReplanning = false
            replan()
        }
    }

    func replan() {
        guard store.context != nil else { return }
        let waiting = store.agentsWaitingHere
        let agents = store.agents
        let sources = agents.map { agent in
            let mayRun = agent.status == .active && store.accountBlock(agent.id) == nil
            let schedules = mayRun ? store.schedules(for: agent.id) : []
            let timed = schedules.compactMap { schedule in
                schedule.timing.map { AgentWakeLogic.Agent.Schedule(id: schedule.id, timing: $0) }
            }
            return AgentWakeLogic.Agent(
                id: agent.id, name: agent.name, schedules: timed, isWaiting: waiting.contains(agent.id),
                needsNetwork: AgentRunnerLogic.needsNetwork(agent.setup, modelRef: agent.modelRef))
        }
        let new = AgentWakeLogic.plan(for: sources, at: now())
        let old = plan
        guard new != old else { return }
        plan = new
        for agent in agents {
            knownIDs.insert(AgentWakeLogic.waitingID(agent.id))
            knownIDs.formUnion(store.schedules(for: agent.id).map { AgentWakeLogic.readyID($0.id) })
        }
        // Nobody who has no agents pays for them at launch.
        guard !knownIDs.isEmpty else { return }
        notifier.remove(
            planned: knownIDs.subtracting(new.ready.map(\.id)).subtracting(new.dueIDs),
            shown: knownIDs.subtracting(new.waiting.map(\.id)).subtracting(new.dueIDs))
        for note in new.ready where old?.ready.contains(note) != true { notifier.show(note) }
        // What waits since before this launch has been said already.
        if let old {
            for note in new.waiting where !old.waiting.contains(where: { $0.id == note.id }) { notifier.show(note) }
        }
        scheduler.wake(at: AgentWakeLogic.wakeAt(new, now: now()), needsNetwork: new.needsNetwork)
    }

    private func askToNotify() {
        Task {
            await notifier.requestPermission()
            // iOS may have dropped what was planned before the answer.
            plan?.ready = []
            replan()
        }
    }

    // MARK: - Runs

    /// Until its task is cancelled, starts what comes due while the user has the app open, and goes on with a sync that had
    /// to wait.
    func runWhileOpen() async {
        var hasCleared = false
        while !Task.isCancelled {
            // The data store may open a moment after the app.
            if !hasCleared, store.context != nil {
                hasCleared = true
                let read = Set(store.agents.map { AgentWakeLogic.doneID($0.id) })
                if !read.isEmpty { notifier.remove(planned: [], shown: read) }
            }
            if models.hasLoaded {
                await runner.runDue(in: .app)
                replan()
            }
            await store.continueSync(now: now())
            try? await Task.sleep(for: .seconds(models.hasLoaded ? 20 : 1))
        }
    }

    /// Uses background time. False when iOS ended it before everything was done.
    func run(in place: AgentRunner.Place) async -> Bool {
        replan()
        // The request that woke the app is used up, so the next one goes out before anything can end this one.
        if let plan { scheduler.wake(at: AgentWakeLogic.wakeAt(plan, now: now()), needsNetwork: plan.needsNetwork) }
        let start = now()
        let hadWork = await runner.runDue(in: place)
        // Before the sync, which may bring runs of another device.
        for agent in store.agents {
            let runs = store.runs(for: agent.id).filter { $0.trigger == .schedule && $0.startedAt >= start }
            let ended = runs.map { (status: $0.status, isNothingNew: $0.isNothingNew) }
            if let note = AgentWakeLogic.endNote(agent.id, name: agent.name, of: ended) { notifier.show(note) }
        }
        if hadWork, !runner.isExpired { await store.sync() }
        replan()
        return !runner.isExpired
    }

    func expire() { runner.expire() }
}
