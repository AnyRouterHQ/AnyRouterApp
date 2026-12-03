import Foundation

enum ThreadListLogic {
    struct Sections {
        var pinned: [ThreadRecord]
        var recent: [ThreadRecord]
        var isEmpty: Bool { pinned.isEmpty && recent.isEmpty }
    }

    /// The sidebar lists this many unpinned chats; "View all" opens the rest in the search screen.
    static let sidebarRecentLimit = 10

    static func sections(from threads: [ThreadRecord]) -> Sections {
        let sorted = threads.filter { !$0.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
        return Sections(pinned: sorted.filter(\.isPinned), recent: Array(sorted.filter { !$0.isPinned }.prefix(sidebarRecentLimit)))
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

    static func renamed(_ proposed: String, current: String) -> String {
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? current : trimmed
    }
}
