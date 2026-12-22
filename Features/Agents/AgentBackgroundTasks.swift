import BackgroundTasks
import Foundation

/// The two kinds of background time, under the ids that `project.yml` permits.
enum AgentBackgroundTask: String, CaseIterable {
    case refresh = "oneni.anyr.app.agents.refresh"
    case processing = "oneni.anyr.app.agents.processing"

    var place: AgentRunner.Place {
        switch self {
        case .refresh: .refresh
        case .processing: .processing
        }
    }

    /// Once, before the launch ends: a second registration of an id stops the app.
    static func registerAll() {
        for kind in allCases {
            _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: kind.rawValue, using: .main) { task in
                nonisolated(unsafe) let launched = task
                MainActor.assumeIsolated {
                    let work = AgentBackgroundWork(AppState.shared.agentWakeUps) { launched.setTaskCompleted(success: $0) }
                    // iOS calls this on a queue of its own, so nothing about it may be isolated.
                    launched.expirationHandler = { @Sendable in Task { await work.expire() } }
                    work.start(in: kind.place)
                }
            }
        }
    }
}

/// One launch by iOS for background time. It has to be told when the work is over, once, also when time runs out.
@MainActor
final class AgentBackgroundWork {
    private let wakeUps: AgentWakeUps?
    private let grace: Duration
    private var complete: ((Bool) -> Void)?

    /// `grace` is the time to take the run back. A request that does not end must not hold the app up longer than iOS allows.
    init(_ wakeUps: AgentWakeUps?, grace: Duration = .seconds(2), complete: @escaping (Bool) -> Void) {
        self.wakeUps = wakeUps
        self.grace = grace
        self.complete = complete
    }

    func start(in place: AgentRunner.Place) {
        guard let wakeUps else { return finish(success: true) }
        Task { finish(success: await wakeUps.run(in: place)) }
    }

    func expire() async {
        wakeUps?.expire()
        try? await Task.sleep(for: grace)
        finish(success: false)
    }

    private func finish(success: Bool) {
        complete?(success)
        complete = nil
    }
}

@MainActor
final class AgentBackgroundScheduler: AgentWakeScheduling {
    func wake(at date: Date?, needsNetwork: Bool) {
        guard let date else {
            for kind in AgentBackgroundTask.allCases { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: kind.rawValue) }
            return
        }
        let processing = BGProcessingTaskRequest(identifier: AgentBackgroundTask.processing.rawValue)
        processing.requiresNetworkConnectivity = needsNetwork
        let requests: [BGTaskRequest] = [BGAppRefreshTaskRequest(identifier: AgentBackgroundTask.refresh.rawValue), processing]
        for request in requests {
            request.earliestBeginDate = date
            // Refused on the Simulator and where the user turned Background App Refresh off. The notification is still there.
            try? BGTaskScheduler.shared.submit(request)
        }
    }
}
