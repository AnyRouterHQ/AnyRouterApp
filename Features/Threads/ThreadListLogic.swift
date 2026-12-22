import Foundation

enum ThreadListLogic {
    struct Sections {
        var pinned: [ThreadRecord]
        var recent: [ThreadRecord]
        var isEmpty: Bool { pinned.isEmpty && recent.isEmpty }
    }

    /// The sidebar lists this many unpinned chats; "View all" opens the rest in the search screen.
    static let sidebarRecentLimit = 10

    /// `recentLimit` nil lists every unpinned chat, as the Chats tab does. The chat of a bot is opened from Bots, so the
    /// lists pass `includesBots` false where Bots is shown; search still finds it.
    static func sections(
        from threads: [ThreadRecord], recentLimit: Int? = sidebarRecentLimit, includesBots: Bool = true
    ) -> Sections {
        let sorted = threads.filter { $0.isListed && !$0.isArchived && (includesBots || $0.agentID == nil) }.sorted { $0.updatedAt > $1.updatedAt }
        let unpinned = sorted.filter { !$0.isPinned }
        return Sections(pinned: sorted.filter(\.isPinned), recent: recentLimit.map { Array(unpinned.prefix($0)) } ?? unpinned)
    }

    /// Chats under one date header.
    struct DateGroup: Identifiable {
        let title: String
        var threads: [ThreadRecord]
        var id: String { title }
    }

    /// `threads` newest first, under the headers Notes uses: Today, Yesterday, Previous 7 Days, Previous 30 Days, then the
    /// month within this year and the year before it.
    static func dateGroups(of threads: [ThreadRecord], now: Date, calendar: Calendar = .current) -> [DateGroup] {
        var groups: [DateGroup] = []
        for thread in threads {
            let title = groupTitle(thread.updatedAt, now: now, calendar: calendar)
            if groups.last?.title == title {
                groups[groups.count - 1].threads.append(thread)
            } else {
                groups.append(DateGroup(title: title, threads: [thread]))
            }
        }
        return groups
    }

    private static func groupTitle(_ date: Date, now: Date, calendar: Calendar) -> String {
        switch daysAgo(date, now: now, calendar: calendar) {
        // A date after today comes from a clock that was set back.
        case ...0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        case 2...7: return String(localized: "Previous 7 Days")
        case 8...30: return String(localized: "Previous 30 Days")
        default:
            let year = calendar.component(.year, from: date)
            guard year == calendar.component(.year, from: now) else { return String(year) }
            return calendar.standaloneMonthSymbols[calendar.component(.month, from: date) - 1]
        }
    }

    /// Counts days from `now`, not the system clock, which `isDateInYesterday` reads.
    static func daysAgo(_ date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day!
    }

    /// What the empty chat list says. Archived chats are not listed there, so it says where they are.
    static func emptyMessage(hasArchived: Bool) -> String {
        hasArchived ? String(localized: "Your archived chats are in Search.") : String(localized: "Your chats show up here.")
    }

    /// The date on a chat row: the time today, "Yesterday", the weekday within the last week, else the day and month, with
    /// the year when it is another one. Under a "Yesterday" header (`dayIsInHeader`) the row shows the time.
    static func dateLabel(_ date: Date, now: Date, calendar: Calendar = .current, dayIsInHeader: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale
        switch daysAgo(date, now: now, calendar: calendar) {
        case 1 where !dayIsInHeader: return String(localized: "Yesterday")
        case 0, 1: formatter.setLocalizedDateFormatFromTemplate("jm")
        case 2..<7: formatter.setLocalizedDateFormatFromTemplate("EEE")
        default:
            let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
            formatter.setLocalizedDateFormatFromTemplate(isThisYear ? "dMMM" : "dMMMy")
        }
        return formatter.string(from: date)
    }

    static func archived(from threads: [ThreadRecord]) -> [ThreadRecord] {
        threads.filter { $0.isListed && $0.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func title(fromFirstMessage text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "New chat" }
        return trimmed.count > 48 ? String(trimmed.prefix(48)) + "…" : trimmed
    }

    static func renamed(_ proposed: String) -> String {
        proposed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
