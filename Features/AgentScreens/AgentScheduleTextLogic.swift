import Foundation

/// The words of a schedule and of an agent's next run. A time is always "not before": iOS decides when an app may run.
enum AgentScheduleTextLogic {
    static let timingNote = "iOS decides when apps can run in the background, so a run can start later than this time. You get a notification when it's due, and tapping it starts the run. For an exact time, use the Run Agent action in Shortcuts."
    static let missedNote = "If several runs were missed, the agent runs once."

    /// What the row of a schedule says about its time. Nil is a rule this version cannot read.
    static func text(_ rule: AgentScheduleRule?, timeZoneID: String, calendar: Calendar = .current) -> String {
        switch rule {
        case nil: return "Made with a newer version of the app"
        case .once(let at): return "Once, not before \(clockTime(of: at, calendar: calendar)) on \(day(at, calendar: calendar))"
        case .daily(let hour, let minute):
            return "Every day, not before \(clock(hour, minute, timeZoneID, calendar))"
        case .weekly(let weekdays, let hour, let minute):
            return "\(days(weekdays, calendar: calendar)), not before \(clock(hour, minute, timeZoneID, calendar))"
        case .interval(let minutes): return interval(minutes: minutes)
        }
    }

    /// Why a slot that is due does not run on this device. `tools` are names; nil means the model, which may
    /// only need a sign-in.
    static func held(tools: String?, needsSignIn: Bool = false) -> String {
        if tools == nil, needsSignIn { return "Sign in to AnyRouter to run this on this device" }
        return "Waiting on this device for \(tools ?? "the agent's model")"
    }

    /// A schedule without a name goes by what it asks.
    static func title(_ title: String, prompt: String) -> String { title.allSatisfy(\.isWhitespace) ? prompt : title }

    static func interval(minutes: Int) -> String {
        if minutes == 60 { return "Every hour" }
        return minutes.isMultiple(of: 60) ? "Every \(minutes / 60) hours" : "Every \(minutes) minutes"
    }

    /// When the next run is due, to stand alone or after "Next: ".
    static func next(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        guard date > now else { return "due now" }
        let time = clockTime(of: date, calendar: calendar)
        switch -ThreadListLogic.daysAgo(date, now: now, calendar: calendar) {
        case 0: return "not before \(time) today"
        case 1: return "not before \(time) tomorrow"
        case 2..<7: return "not before \(time) on \(format(date, "EEEE", calendar))"
        default: return "not before \(time) on \(day(date, calendar: calendar))"
        }
    }

    /// Weekdays by number, 1 for Monday, as the wire format counts them. `calendar` lists its names from Sunday.
    static func days(_ weekdays: Set<Int>, calendar: Calendar = .current) -> String {
        switch weekdays {
        case Set(1...7): "Every day"
        case Set(1...5): "Weekdays"
        case [6, 7]: "Weekends"
        default:
            weekdays.filter((1...7).contains).sorted().map { calendar.shortWeekdaySymbols[$0 % 7] }.joined(separator: ", ")
        }
    }

    /// A clock time is read in the schedule's own time zone, so another zone than the device's is named.
    private static func clock(_ hour: Int, _ minute: Int, _ timeZoneID: String, _ calendar: Calendar) -> String {
        var gmt = calendar
        gmt.timeZone = .gmt
        let time = clockTime(of: Date(timeIntervalSinceReferenceDate: Double(hour * 3600 + minute * 60)), calendar: gmt)
        return timeZoneID == calendar.timeZone.identifier ? time : "\(time) \(place(timeZoneID)) time"
    }

    /// "Asia/Ho_Chi_Minh" is "Ho Chi Minh".
    static func place(_ timeZoneID: String) -> String {
        timeZoneID.split(separator: "/").suffix(1).joined().replacingOccurrences(of: "_", with: " ")
    }

    private static func clockTime(of date: Date, calendar: Calendar) -> String { format(date, "jm", calendar) }
    private static func day(_ date: Date, calendar: Calendar) -> String { format(date, "dMMMM", calendar) }

    private static func format(_ date: Date, _ template: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
