import Foundation

/// When a schedule is due, as its wire document: `{kind:"once",at}`, `{kind:"daily",hour,minute}`,
/// `{kind:"weekly",weekdays,hour,minute}` (1 is Monday) or `{kind:"interval",minutes}`.
enum AgentScheduleRule: Hashable, Sendable {
    case once(Date)
    case daily(hour: Int, minute: Int)
    case weekly(weekdays: Set<Int>, hour: Int, minute: Int)
    case interval(minutes: Int)
}

extension AgentScheduleRule: Codable {
    private enum Kind: String, Codable { case once, daily, weekly, interval }
    private enum CodingKeys: String, CodingKey { case kind, at, hour, minute, weekdays, minutes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .once:
            self = .once(AgentInstanceClock.date(fromMillis: try c.decode(Int64.self, forKey: .at)))
        case .daily:
            self = .daily(hour: try c.decode(Int.self, forKey: .hour), minute: try c.decode(Int.self, forKey: .minute))
        case .weekly:
            self = .weekly(
                weekdays: Set(try c.decode([Int].self, forKey: .weekdays)),
                hour: try c.decode(Int.self, forKey: .hour), minute: try c.decode(Int.self, forKey: .minute))
        case .interval:
            self = .interval(minutes: try c.decode(Int.self, forKey: .minutes))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .once(let at):
            try c.encode(Kind.once, forKey: .kind)
            try c.encode(AgentInstanceClock.millis(from: at), forKey: .at)
        case .daily(let hour, let minute):
            try c.encode(Kind.daily, forKey: .kind)
            try c.encode(hour, forKey: .hour)
            try c.encode(minute, forKey: .minute)
        case .weekly(let weekdays, let hour, let minute):
            try c.encode(Kind.weekly, forKey: .kind)
            try c.encode(weekdays.sorted(), forKey: .weekdays)
            try c.encode(hour, forKey: .hour)
            try c.encode(minute, forKey: .minute)
        case .interval(let minutes):
            try c.encode(Kind.interval, forKey: .kind)
            try c.encode(minutes, forKey: .minutes)
        }
    }

    /// Whether the server takes the rule. A single time must still be ahead of `now`.
    func isValid(now: Date) -> Bool {
        func isTime(_ hour: Int, _ minute: Int) -> Bool { (0..<24).contains(hour) && (0..<60).contains(minute) }
        switch self {
        case .once(let at): return at > now
        case .daily(let hour, let minute): return isTime(hour, minute)
        case .weekly(let weekdays, let hour, let minute):
            return !weekdays.isEmpty && weekdays.isSubset(of: 1...7) && isTime(hour, minute)
        case .interval(let minutes):
            return (AgentLimits.intervalMinutes...AgentLimits.intervalMinutesMax).contains(minutes)
        }
    }
}

/// The slots of one schedule. Every device computes the same ones, because AnyRouter tells two runs of one slot apart by
/// `(scheduleId, dueAt)`: clock times are read in the schedule's own time zone, and an interval counts from `createdAt`.
///
/// A time that a clock change skips (02:30 on the spring night) is due at the next minute that exists; a time that
/// happens twice is due the first time only.
struct AgentScheduleTiming: Equatable, Sendable {
    var rule: AgentScheduleRule
    var timeZone: TimeZone
    var createdAt: Date
    /// Slots up to this moment are not due: the schedule did not exist yet, was off, or had another rule.
    var activeFrom: Date
    var lastRunAt: Date?

    /// The slot to run now, or nil. Slots missed while the device slept count once: only the latest one is due.
    func dueSlot(at now: Date) -> Date? {
        guard let latest = slot(near: now, forward: false), latest > activeFrom else { return nil }
        if let lastRunAt, latest <= lastRunAt { return nil }
        return latest
    }

    /// The first slot after `date`, or nil when there is none left.
    func nextSlot(after date: Date) -> Date? { slot(near: max(date, activeFrom), forward: true) }

    /// The first slot after `date`, or the last one at or before it.
    private func slot(near date: Date, forward: Bool) -> Date? {
        switch rule {
        case .once(let at):
            return (at > date) == forward ? at : nil
        case .daily(let hour, let minute):
            return slot(near: date, forward: forward, weekdays: Set(1...7), hour: hour, minute: minute)
        case .weekly(let weekdays, let hour, let minute):
            return slot(near: date, forward: forward, weekdays: weekdays, hour: hour, minute: minute)
        case .interval(let minutes):
            // Whole milliseconds, as on the wire, so every device gets the same slot to the last digit.
            let start = AgentInstanceClock.millis(from: createdAt)
            let step = Int64(max(minutes, AgentLimits.intervalMinutes)) * 60_000
            let passed = max(AgentInstanceClock.millis(from: date) - start, 0) / step
            let index = forward ? passed + 1 : passed
            return index >= 1 ? AgentInstanceClock.date(fromMillis: start + index * step) : nil
        }
    }

    private func slot(near date: Date, forward: Bool, weekdays: Set<Int>, hour: Int, minute: Int) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: date)
        let time = DateComponents(hour: hour, minute: minute, second: 0)
        // Eight days reach the same weekday again when today's slot is on the other side of `date`.
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: forward ? offset : -offset, to: today),
                weekdays.contains((calendar.component(.weekday, from: day) + 5) % 7 + 1),
                let slot = calendar.nextDate(
                    after: day.addingTimeInterval(-1), matching: time, matchingPolicy: .nextTime, repeatedTimePolicy: .first,
                    direction: .forward)
            else { continue }
            if (slot > date) == forward { return slot }
        }
        return nil
    }
}
