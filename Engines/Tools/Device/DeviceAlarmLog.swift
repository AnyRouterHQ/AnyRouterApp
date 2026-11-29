import Foundation

/// The alarms the agent set, with the label and plan iOS does not hand back. The list joins it with the ids iOS still
/// holds, and an entry iOS no longer holds is dropped (device tools D3).
final class DeviceAlarmLog: @unchecked Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var plan: AlarmPlan
    }

    private static let key = "deviceTools.alarms"
    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var entries: [Entry] { lock.withLock { read() } }

    func add(_ entry: Entry) {
        lock.withLock { write(read() + [entry]) }
    }

    func remove(_ id: UUID) {
        lock.withLock { write(read().filter { $0.id != id }) }
    }

    /// The entries iOS still holds, in the order they were set. The others are dropped.
    func kept(_ held: Set<UUID>) -> [Entry] {
        lock.withLock {
            let kept = read().filter { held.contains($0.id) }
            write(kept)
            return kept
        }
    }

    private func read() -> [Entry] {
        guard let data = defaults.data(forKey: Self.key), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries
    }

    private func write(_ entries: [Entry]) {
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
