import Foundation

/// The words of a schedule and of an agent's next run. A time is always "not before": iOS decides when an app may run.
enum AgentScheduleTextLogic {
    static let timingNote = "iOS decides when apps can run in the background, so a run can start later than this time. You get a notification when it's due, and tapping it starts the run. For an exact time, use the Run Bot action in Shortcuts."
    static let missedNote = "If several runs were missed, the bot runs once."
    static let plannedByBot = "Planned by the bot"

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
        return "Waiting on this device for \(tools ?? "the bot's model")"
    }

    /// For the row that leads to the schedules. Only those that are on count.
    static func count(_ schedules: Int) -> String {
        schedules == 0 ? "When you ask" : schedules == 1 ? "1 schedule" : "\(schedules) schedules"
    }

    /// What turning a schedule on leads to: how often it runs, what that costs, and that the time is not exact.
    static func meaning(_ rule: AgentScheduleRule, setup: AgentConfig, modelRef: String?) -> String {
        [runs(rule, limit: setup.maxRunsPerDay), cost(modelRef, fallback: setup.fallbackModelRef),
         "iOS decides the exact time, so a run can start later."].joined(separator: " ")
    }

    private static func runs(_ rule: AgentScheduleRule, limit: Int) -> String {
        switch rule {
        case .once: return "This is 1 run."
        case .daily: return "This is 1 run a day."
        case .weekly(let weekdays, _, _): return weekdays.count == 1 ? "This is 1 run a week." : "This is \(weekdays.count) runs a week."
        case .interval(let minutes):
            let runs = 1_440 / max(minutes, 1)
            if runs < 1 { return "This is less than 1 run a day." }
            if runs > limit { return "This is up to \(runs) runs a day, and this bot stops at \(limit)." }
            return runs == 1 ? "This is up to 1 run a day." : "This is up to \(runs) runs a day."
        }
    }

    /// A model that needs the open app runs scheduled work only through its fallback.
    private static func cost(_ modelRef: String?, fallback: String?) -> String {
        let model = AgentFormLogic.runsInBackground(modelRef) ? modelRef : fallback
        guard AgentFormLogic.runsInBackground(modelRef) || fallback != nil else {
            return "Its model works only while the app is open, so a run waits until then."
        }
        if model == ApplePCCLogic.modelID { return "Each run sends its messages to \(ApplePCCLogic.place) and costs nothing." }
        return model.flatMap(AgentRunnerLogic.source) == .anyrouter
            ? "Each run uses your AnyRouter plan and credit." : "Its model runs on this device and costs nothing."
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
