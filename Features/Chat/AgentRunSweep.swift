import Foundation
import SwiftData

@MainActor
enum AgentRunSweep {
    static func run(_ context: ModelContext) {
        guard let runs = try? context.fetch(FetchDescriptor<AgentRunRecord>()) else { return }
        for run in runs {
            let status = AgentRunLogic.afterRelaunch(run.status)
            guard status != run.status else { continue }
            run.status = status
            let id = run.messageID
            let replies = try? context.fetch(FetchDescriptor<MessageRecord>(predicate: #Predicate { $0.id == id }))
            guard let reply = replies?.first else { continue }
            let steps = AgentRunLogic.settled(reply.toolSteps, sideEffects: run.state.sideEffects)
            if steps != reply.toolSteps { reply.toolSteps = steps }
        }
        try? context.save()
    }
}
