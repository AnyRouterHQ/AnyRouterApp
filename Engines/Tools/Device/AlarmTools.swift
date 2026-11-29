import Foundation

/// The alarm tools and what they share: the alarms iOS holds, the app's log of them, and the device's clock (device
/// tools D3). Setting and cancelling are writes, asked every time with the exact alarm on the card; listing reads only
/// the app's own alarms. Times are read in the device's time zone.
struct AlarmTools: Sendable {
    let scheduler: any AlarmScheduling
    let log: DeviceAlarmLog
    var now: @Sendable () -> Date = { Date() }
    var timeZone: TimeZone = .autoupdatingCurrent

    var all: [any BuiltInTool] { [AlarmSetTool(alarms: self), AlarmListTool(alarms: self), AlarmCancelTool(alarms: self)] }

    private struct Day: Sendable {
        let day: Locale.Weekday
        let short: String
    }

    /// Monday first, as the card names the days.
    private static let week = [
        Day(day: .monday, short: "Mon"), Day(day: .tuesday, short: "Tue"), Day(day: .wednesday, short: "Wed"),
        Day(day: .thursday, short: "Thu"), Day(day: .friday, short: "Fri"), Day(day: .saturday, short: "Sat"),
        Day(day: .sunday, short: "Sun"),
    ]

    static func shortID(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

    // MARK: Reading the arguments

    func plan(_ arguments: JSONValue) throws -> AlarmPlan {
        guard let text = arguments["time"]?.string else { throw BuiltInToolError("Missing the \"time\" argument.") }
        let (hour, minute) = try Self.time(text)
        let label = arguments["label"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let days = try arguments["repeat"]?.string.map(Self.days) ?? []
        let date = arguments["date"]?.string
        guard days.isEmpty else {
            guard date == nil else { throw BuiltInToolError("Give a date or repeat days, not both.") }
            return AlarmPlan(label: label, rings: .weekly(hour: hour, minute: minute, days: days))
        }
        let ring = try date.map { try day($0, hour: hour, minute: minute) } ?? nextRing(hour: hour, minute: minute, days: [])
        return AlarmPlan(label: label, rings: .once(ring))
    }

    /// "06:30", "6:30", "18:05", "6:30 pm", "6am".
    static func time(_ text: String) throws -> (hour: Int, minute: Int) {
        let unreadable = BuiltInToolError("Could not read the time “\(text)”. Give 24-hour local time like 06:30.")
        var clock = text.lowercased().filter { !$0.isWhitespace && $0 != "." }
        var half: Int?
        if clock.hasSuffix("am") || clock.hasSuffix("pm") {
            half = clock.hasSuffix("pm") ? 12 : 0
            clock.removeLast(2)
        }
        let parts = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, var hour = Int(parts[0]), let minute = Int(parts.count == 2 ? parts[1] : "00"),
            parts.count == 1 || parts[1].count == 2, (0...59).contains(minute)
        else { throw unreadable }
        if let half {
            guard (1...12).contains(hour) else { throw unreadable }
            hour = hour % 12 + half
        }
        guard (0...23).contains(hour) else { throw unreadable }
        return (hour, minute)
    }

    /// "weekdays", "weekends", "daily", days such as "mon, wed and fri", or a span such as "mon-fri", Monday first.
    static func days(_ text: String) throws -> [Locale.Weekday] {
        var days = Set<Locale.Weekday>()
        let spans = text.lowercased().replacingOccurrences(of: #"\s*(-|–|\bto\b)\s*"#, with: "-", options: .regularExpression)
        for word in spans.split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init) where !["and", "every", "on"].contains(word) {
            let ends = word.split(separator: "-").map(String.init)
            if ends.count == 2, let first = index(of: ends[0]), let last = index(of: ends[1]) {
                days.formUnion((0...((last - first + 7) % 7)).map { week[(first + $0) % 7].day })
                continue
            }
            switch word {
            case "daily", "day", "everyday": days.formUnion(week.map(\.day))
            case "weekdays", "weekday": days.formUnion(week.prefix(5).map(\.day))
            case "weekends", "weekend": days.formUnion(week.suffix(2).map(\.day))
            default:
                guard let day = index(of: word) else {
                    throw BuiltInToolError("Could not read the repeat days “\(text)”. Use weekdays, weekends, daily, or days like mon,wed,fri.")
                }
                days.insert(week[day].day)
            }
        }
        return week.map(\.day).filter(days.contains)
    }

    /// The place in the week of the day `word` starts with: "tue", "tues" and "tuesdays" are all Tuesday.
    private static func index(of word: String) -> Int? {
        week.firstIndex { word.hasPrefix($0.short.lowercased()) }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The next time at hour:minute, on one of `days`, or on any day when there are none.
    private func nextRing(hour: Int, minute: Int, days: [Locale.Weekday]) -> Date {
        let calendar = self.calendar, start = now()
        // Calendar counts weekdays from Sunday = 1.
        let numbers: [Int?] = days.isEmpty ? [nil] : Self.week.indices.filter { days.contains(Self.week[$0].day) }.map { Optional(($0 + 1) % 7 + 1) }
        return numbers.compactMap {
            calendar.nextDate(after: start, matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: $0), matchingPolicy: .nextTime)
        }.reduce(Date.distantFuture) { min($0, $1) }
    }

    /// hour:minute on the day `text` names as YYYY-MM-DD, which must be still to come.
    private func day(_ text: String, hour: Int, minute: Int) throws -> Date {
        let unreadable = BuiltInToolError("Could not read the date “\(text)”. Give it as YYYY-MM-DD.")
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { throw unreadable }
        let calendar = self.calendar
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute)
        guard wanted.isValidDate(in: calendar), let ring = calendar.date(from: wanted) else { throw unreadable }
        guard ring > now() else { throw BuiltInToolError("That time has already passed.") }
        return ring
    }

    // MARK: What iOS holds

    /// The ids of the app's alarms iOS still holds.
    func held() throws -> Set<UUID> {
        do {
            return try scheduler.scheduledIDs()
        } catch {
            throw BuiltInToolError("iOS did not give the alarms: \(error.localizedDescription)")
        }
    }

    /// The alarm the call names by id, among those iOS still holds, with what the log knows of it.
    func target(_ arguments: JSONValue) throws -> (id: UUID, plan: AlarmPlan?) {
        guard let given = arguments["id"]?.string, !given.isEmpty else { throw BuiltInToolError("Missing the \"id\" argument.") }
        let key = String(given.trimmingCharacters(in: .whitespaces).lowercased().prefix(8))
        guard let id = try held().first(where: { Self.shortID($0) == key }) else {
            throw BuiltInToolError("No alarm set by AnyRouter has the id “\(given)”. alarm_list names them.")
        }
        return (id, log.entries.first { $0.id == id }?.plan)
    }

    // MARK: What the card, the model and the list read

    /// "Alarm “Wake up”, tomorrow 6:30, weekdays", with `noun` in place of "Alarm".
    func describe(_ plan: AlarmPlan, noun: String = "Alarm") -> String {
        let named = plan.label.isEmpty ? noun : "\(noun) “\(plan.label)”"
        switch plan.rings {
        case .once(let date):
            return "\(named), \(when(date))"
        case .weekly(let hour, let minute, let days):
            return "\(named), \(when(nextRing(hour: hour, minute: minute, days: days))), \(Self.repeatText(days))"
        }
    }

    /// "weekdays", "weekends", "every day", or "every Mon, Wed and Fri".
    static func repeatText(_ days: [Locale.Weekday]) -> String {
        let all = week.map(\.day)
        if days == all { return "every day" }
        if days == Array(all.prefix(5)) { return "weekdays" }
        if days == Array(all.suffix(2)) { return "weekends" }
        let names = week.filter { days.contains($0.day) }.map(\.short)
        return "every " + (names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1])
    }

    /// "today 6:30", "tomorrow 6:30", "Fri 6:30" within the week, else "Fri 25 Dec 6:30", with the year when it is not this one.
    private func when(_ date: Date) -> String {
        let calendar = self.calendar, today = now()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        switch calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day {
        case 0?: format.dateFormat = "'today' H:mm"
        case 1?: format.dateFormat = "'tomorrow' H:mm"
        case let days? where days < 7: format.dateFormat = "EEE H:mm"
        default:
            let thisYear = calendar.component(.year, from: date) == calendar.component(.year, from: today)
            format.dateFormat = thisYear ? "EEE d MMM H:mm" : "EEE d MMM yyyy H:mm"
        }
        return format.string(from: date)
    }
}

/// `alarm_set`: an alarm that rings once or every week, even in silent mode.
struct AlarmSetTool: BuiltInTool {
    let alarms: AlarmTools
    let name = "alarm_set"
    let title = "Set an alarm"
    let summary = "Set an alarm that rings even in silent mode"
    let description = "Set an alarm that rings on this device even in silent mode, to wake the user. Local 24-hour time, once or on repeat days such as weekdays."
    let schema: JSONSchema = #"{"type":"object","properties":{"time":{"type":"string","description":"Local time, 24-hour, like 06:30."},"label":{"type":"string","description":"What the alarm shows when it rings, like Wake up."},"repeat":{"type":"string","description":"Days it repeats every week: weekdays, weekends, daily, or days like mon,wed,fri. Leave out for one alarm."},"date":{"type":"string","description":"YYYY-MM-DD for a one-time alarm on a later day. Leave out for the next time it comes."}},"required":["time"]}"#
    let sideEffect: ToolSideEffect = .write
    let permission: DevicePermission? = .alarms

    func approvalNote(for arguments: JSONValue) async throws -> String? {
        let plan = try alarms.plan(arguments)
        return "\(alarms.describe(plan)). It sounds in silent mode."
    }

    func run(_ arguments: JSONValue) async throws -> String {
        let plan = try alarms.plan(arguments)
        let id = UUID()
        do {
            try await alarms.scheduler.schedule(plan, id: id)
        } catch AlarmSchedulingError.tooMany {
            throw BuiltInToolError("iOS already holds as many alarms as AnyRouter may set. Cancel one with alarm_cancel first.")
        } catch {
            throw BuiltInToolError("iOS did not set the alarm: \(error.localizedDescription)")
        }
        alarms.log.add(DeviceAlarmLog.Entry(id: id, plan: plan))
        return "Set: \(alarms.describe(plan)). Its id is \(AlarmTools.shortID(id))."
    }
}

/// `alarm_list`: the alarms this app set that iOS still holds. The Clock app's alarms are not visible to apps.
struct AlarmListTool: BuiltInTool {
    let alarms: AlarmTools
    let name = "alarm_list"
    let title = "List alarms"
    let summary = "The alarms AnyRouter set"
    let description = "List the alarms this app set, with their ids. Alarms from the Clock app are not visible."
    let schema: JSONSchema = #"{"type":"object","properties":{}}"#

    func run(_ arguments: JSONValue) async throws -> String {
        let held = try alarms.held()
        let entries = alarms.log.kept(held)
        let known = Set(entries.map(\.id))
        let lines = entries.map { "- \(alarms.describe($0.plan)) (id \(AlarmTools.shortID($0.id)))" }
            + held.subtracting(known).map { "- An alarm with no saved details (id \(AlarmTools.shortID($0)))" }.sorted()
        guard !lines.isEmpty else { return "AnyRouter has no alarms set. Alarms from the Clock app are not visible here." }
        return "Alarms AnyRouter set:\n" + lines.joined(separator: "\n")
    }
}

/// `alarm_cancel`: cancels one alarm this app set, by its id.
struct AlarmCancelTool: BuiltInTool {
    let alarms: AlarmTools
    let name = "alarm_cancel"
    let title = "Cancel an alarm"
    let summary = "Cancel an alarm AnyRouter set"
    let description = "Cancel an alarm this app set, by the id alarm_set or alarm_list gave."
    let schema: JSONSchema = #"{"type":"object","properties":{"id":{"type":"string","description":"The alarm's id."}},"required":["id"]}"#
    let sideEffect: ToolSideEffect = .write
    let permission: DevicePermission? = .alarms

    func approvalNote(for arguments: JSONValue) async throws -> String? {
        let target = try alarms.target(arguments)
        return "Cancel \(named(target))."
    }

    func run(_ arguments: JSONValue) async throws -> String {
        let target = try alarms.target(arguments)
        do {
            try alarms.scheduler.cancel(target.id)
        } catch {
            throw BuiltInToolError("iOS did not cancel the alarm: \(error.localizedDescription)")
        }
        alarms.log.remove(target.id)
        return "Cancelled \(named(target))."
    }

    private func named(_ target: (id: UUID, plan: AlarmPlan?)) -> String {
        guard let plan = target.plan else { return "the alarm with id \(AlarmTools.shortID(target.id))" }
        return alarms.describe(plan, noun: "the alarm")
    }
}
