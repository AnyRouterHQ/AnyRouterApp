import Foundation

/// The follow-ups that a bot plans for itself: a schedule for one time, told apart by its id. The id is what AnyRouter keeps
/// of a schedule and gives back to every device, while it takes no field that it does not know.
enum AgentFollowUpLogic {
    static let name = "plan_follow_up"
    /// Those of one bot that have not run yet.
    static let mostOpen = 3
    static let leastDelay: TimeInterval = 15 * 60
    static let mostDelay: TimeInterval = 30 * 86_400
    static let promptLength = 500
    /// How long after its time a follow-up stays.
    static let keptAfter: TimeInterval = 86_400

    /// The first block of the id. With version 8, which is free for an app's own use, no other schedule has such an id.
    private static let mark = "f0110f00-"
    private static let version: Character = "8"
    private static let versionPlace = 14

    /// One for each reply, so a reply plans at most one, also when it is written on after a relaunch.
    static func id(for replyID: UUID) -> String {
        var id = Array(mark + replyID.uuidString.lowercased().dropFirst(mark.count))
        id[versionPlace] = version
        return String(id)
    }

    static func isFollowUp(_ scheduleID: String) -> Bool {
        scheduleID.hasPrefix(mark) && scheduleID.dropFirst(versionPlace).first == version
    }

    /// It has had its time: it ran, or it was switched off until that was over.
    static func isSpent(_ rule: AgentScheduleRule?, isEnabled: Bool, lastRunAt: Date?, now: Date) -> Bool {
        guard case .once(let at) = rule else { return false }
        if let lastRunAt, lastRunAt >= at { return true }
        return !isEnabled && at <= now
    }

    /// What to do and when, from the arguments of the tool.
    static func order(from arguments: JSONValue, now: Date, timeZone: TimeZone) throws -> (prompt: String, date: Date) {
        let what = arguments["what"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let prompt = what, !prompt.isEmpty else { throw BuiltInToolError("Say what to do then.") }
        guard prompt.utf16.count <= promptLength else { throw BuiltInToolError("Keep what to do to \(promptLength) characters.") }
        let delay = arguments["in_minutes"]?.number.map { now.addingTimeInterval($0 * 60) }
        let named = arguments["at"]?.string.flatMap { date($0, timeZone: timeZone) }
        guard let planned = delay == nil ? named : delay,
            (leastDelay...mostDelay).contains(planned.timeIntervalSince(now))
        else {
            throw BuiltInToolError(
                "Choose a time from \(Int(leastDelay / 60)) minutes to \(Int(mostDelay / 86_400)) days ahead, with in_minutes or at. "
                    + "It is now \(text(now, timeZone: timeZone)).")
        }
        return (prompt, planned)
    }

    /// A local time such as "2026-01-31T09:00", with or without seconds or an offset.
    static func date(_ text: String, timeZone: TimeZone) -> Date? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "T")
        let format = formatter(timeZone)
        for pattern in ["yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss"] {
            format.dateFormat = pattern
            if let date = format.date(from: words) { return date }
        }
        return nil
    }

    static func text(_ date: Date, timeZone: TimeZone) -> String {
        let format = formatter(timeZone)
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return format.string(from: date)
    }

    private static func formatter(_ timeZone: TimeZone) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        return format
    }
}
