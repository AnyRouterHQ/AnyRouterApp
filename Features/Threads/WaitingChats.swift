import SwiftData
import SwiftUI

extension EnvironmentValues {
    /// The chats whose reply waits for an answer about a tool.
    @Entry var waitingChats: Set<UUID> = []
}

extension AgentRunRecord {
    static var asksUser: Predicate<AgentRunRecord> {
        let status = AgentRunStatus.awaitingApproval.rawValue
        return #Predicate { $0.statusRaw == status }
    }
}

/// Reads `waitingChats` once for a window, so a row does not ask the store.
struct WaitingChats: ViewModifier {
    @Query(filter: AgentRunRecord.asksUser) private var runs: [AgentRunRecord]

    func body(content: Content) -> some View { content.environment(\.waitingChats, Set(runs.map(\.threadID))) }
}
