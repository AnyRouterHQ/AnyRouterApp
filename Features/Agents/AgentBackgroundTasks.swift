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
                MainActor.assumeIsolated { AgentBackgroundWork(launched).start(in: kind.place) }
            }
        }
    }
}

/// One launch by iOS for background time. It has to be told when the work is over, once, also when time runs out.
@MainActor
private final class AgentBackgroundWork {
    private var task: BGTask?

    init(_ task: BGTask) { self.task = task }

    func start(in place: AgentRunner.Place) {
        guard let wakeUps = AppState.shared.agentWakeUps else { return finish(success: true) }
        // iOS calls this on a queue of its own, so nothing about it may be isolated.
        task?.expirationHandler = { @Sendable in
            Task { @MainActor in
                wakeUps.expire()
                // Time to take the run back. A request that does not end must not hold the app up longer than iOS allows.
                try? await Task.sleep(for: .seconds(2))
                self.finish(success: false)
            }
        }
        Task { self.finish(success: await wakeUps.run(in: place)) }
    }

    private func finish(success: Bool) {
        task?.setTaskCompleted(success: success)
        task = nil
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
