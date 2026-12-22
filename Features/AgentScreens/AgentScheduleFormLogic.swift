import Foundation

/// The choices of the schedule editor. Each kind keeps its own values, so looking at another kind loses nothing.
struct AgentScheduleFormLogic: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case once, daily, weekly, interval

        var id: String { rawValue }

        var title: String {
            switch self {
            case .once: "Once"
            case .daily: "Every day"
            case .weekly: "On chosen days"
            case .interval: "Every few hours"
            }
        }
    }

    /// Minutes, changed an hour at a time.
    static let intervals = AgentLimits.intervalMinutes...AgentLimits.intervalMinutesMax

    var kind = Kind.daily
    var hour = 9
    var minute = 0
    var weekdays: Set<Int> = Set(1...5)
    var date: Date
    var minutes = 6 * 60

    init(rule: AgentScheduleRule, now: Date) {
        date = now.addingTimeInterval(3_600)
        switch rule {
        case .once(let at):
            kind = .once
            date = at
        case .daily(let hour, let minute):
            (self.hour, self.minute) = (hour, minute)
        case .weekly(let weekdays, let hour, let minute):
            kind = .weekly
            (self.weekdays, self.hour, self.minute) = (weekdays, hour, minute)
        case .interval(let minutes):
            kind = .interval
            self.minutes = minutes
        }
    }

    var rule: AgentScheduleRule {
        switch kind {
        case .once: .once(date)
        case .daily: .daily(hour: hour, minute: minute)
        case .weekly: .weekly(weekdays: weekdays, hour: hour, minute: minute)
        case .interval: .interval(minutes: minutes)
        }
    }

    mutating func toggle(_ weekday: Int) {
        if weekdays.remove(weekday) == nil { weekdays.insert(weekday) }
    }

    /// Monday to Sunday in the order the calendar's week starts, as the numbers of the wire format.
    static func weekdayOrder(calendar: Calendar = .current) -> [Int] {
        (0..<7).map { (calendar.firstWeekday + 5 + $0) % 7 + 1 }
    }
}
