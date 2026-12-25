/// The bots of the list that a press and hold on Bots opens: those that need the user first.
enum BotQuickListLogic {
    /// More would not fit above the tab bar without scrolling. Bots lists every one.
    static let limit = 8

    struct Entry: Equatable, Identifiable {
        var id: String
        var name: String
        /// Why the bot needs the user, nil when it does not.
        var note: String?
    }

    static func entries(_ rows: [AgentListLogic.Row]) -> [Entry] {
        let sorted = AgentListLogic.sorted(rows)
        let first = sorted.filter { $0.status.asksForAttention }
        let rest = sorted.filter { !$0.status.asksForAttention }
        return (first + rest).prefix(limit).map { row in
            Entry(id: row.id, name: row.name, note: row.status.asksForAttention ? row.line : nil)
        }
    }
}
