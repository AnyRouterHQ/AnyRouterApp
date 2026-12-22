import Foundation
import Observation

/// What the person did on the cards of their replies: which rows they ticked, and which option they chose. It holds the
/// ids of the replies and the numbers of the rows, never a word of them.
@MainActor @Observable
final class RichStateStore {
    static let shared = RichStateStore()
    static let limit = 500
    static let defaultsKey = "rich.picks"

    private struct Entry: Codable {
        var card: String
        var rows: [Int]
    }

    private var entries: [Entry]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// The rows the person changed on a card. On a checklist a row the model had ticked can be one, and is then open.
    func rows(of card: String) -> Set<Int> { Set(entries.first { $0.card == card }?.rows ?? []) }

    func toggle(_ row: Int, of card: String) { set(rows(of: card).symmetricDifference([row]), of: card) }

    func set(_ rows: Set<Int>, of card: String) {
        entries.removeAll { $0.card == card }
        if !rows.isEmpty { entries.append(Entry(card: card, rows: rows.sorted())) }
        // The cards touched longest ago go first.
        entries = Array(entries.suffix(Self.limit))
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.defaultsKey)
    }
}
