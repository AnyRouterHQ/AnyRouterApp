import Foundation

/// One alarm the agent sets, resolved on the device's clock (device tools D3).
struct AlarmPlan: Codable, Equatable, Sendable {
    enum Rings: Codable, Equatable, Sendable {
        /// Once, at this moment.
        case once(Date)
        /// At this local time on these days, Monday first, every week.
        case weekly(hour: Int, minute: Int, days: [Locale.Weekday])
    }

    /// What the alarm says when it rings; empty for none.
    var label: String
    var rings: Rings
}

/// The alarms iOS holds for the app, so tests use a fake. iOS forgets a one-time alarm once it rings.
protocol AlarmScheduling: Sendable {
    func schedule(_ plan: AlarmPlan, id: UUID) async throws
    /// The ids of the app's alarms iOS still holds.
    func scheduledIDs() throws -> Set<UUID>
    func cancel(_ id: UUID) throws
}

/// What iOS reports when it will not take an alarm.
enum AlarmSchedulingError: Error, Equatable {
    /// The app already has as many alarms as iOS allows.
    case tooMany
}
