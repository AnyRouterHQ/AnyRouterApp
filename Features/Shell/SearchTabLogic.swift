import Foundation

/// The unified search of the Search tab: chats, tasks, artifacts and bots, with the same fold as chat search.
enum SearchTabLogic {
    struct Results: Equatable, Sendable {
        var chats: [UUID] = []
        var tasks: [String] = []
        var artifacts: [String] = []
        var bots: [String] = []

        var isEmpty: Bool { chats.isEmpty && tasks.isEmpty && artifacts.isEmpty && bots.isEmpty }
    }

    static func results(
        query: String,
        chats: [ThreadSearchLogic.Hit],
        tasks: [AgentTaskItem],
        artifacts: [ArtifactListItem],
        bots: [AgentInstanceRecord]
    ) -> Results {
        let needle = ThreadSearchLogic.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return Results() }
        let hits = (text: String?) -> Bool { $0.map { ThreadSearchLogic.fold($0).contains(needle) } ?? false }
        return Results(
            chats: chats.map(\.thread.id),
            tasks: tasks.filter { hits($0.title) || hits($0.detail) || hits($0.botName) }.map(\.id),
            artifacts: artifacts.filter { hits($0.title) }.map(\.id),
            bots: bots.filter { hits($0.name) }.map(\.id))
    }
}
