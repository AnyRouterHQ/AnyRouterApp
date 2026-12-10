import Foundation

enum ThreadListLogic {
    struct Sections {
        var pinned: [ThreadRecord]
        var recent: [ThreadRecord]
        var isEmpty: Bool { pinned.isEmpty && recent.isEmpty }
    }

    /// The sidebar lists this many unpinned chats; "View all" opens the rest in the search screen.
    static let sidebarRecentLimit = 10

    /// `recentLimit` nil lists every unpinned chat, as the Chats tab does.
    static func sections(from threads: [ThreadRecord], recentLimit: Int? = sidebarRecentLimit) -> Sections {
        let sorted = threads.filter { !$0.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
        let unpinned = sorted.filter { !$0.isPinned }
        return Sections(pinned: sorted.filter(\.isPinned), recent: recentLimit.map { Array(unpinned.prefix($0)) } ?? unpinned)
    }

    /// The date on a chat row, as in Messages: the time today, "Yesterday", the weekday within the last week, else the day and month.
    static func dateLabel(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.setLocalizedDateFormatFromTemplate("jm")
        } else if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday")
        } else if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day,
                  days > 0, days < 7 {
            formatter.setLocalizedDateFormatFromTemplate("EEE")
        } else {
            formatter.setLocalizedDateFormatFromTemplate("dMMM")
        }
        return formatter.string(from: date)
    }

    static func archived(from threads: [ThreadRecord]) -> [ThreadRecord] {
        threads.filter(\.isArchived).sorted { $0.updatedAt > $1.updatedAt }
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
