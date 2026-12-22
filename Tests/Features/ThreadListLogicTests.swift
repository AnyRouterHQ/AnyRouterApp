import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct ThreadListLogicTests {
    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer.anyRouter(inMemory: true))
    }

    private func thread(_ context: ModelContext, _ title: String, pinned: Bool = false,
                        age: TimeInterval = 0, messages: [String] = []) -> ThreadRecord {
        let t = ThreadRecord(title: title, createdAt: Date(timeIntervalSince1970: 1_000_000 - age), isPinned: pinned)
        context.insert(t)
        for text in messages {
            let m = MessageRecord(role: .user, content: text)
            context.insert(m)
            m.thread = t
        }
        return t
    }

    @Test func pinnedAreSeparatedAndEachGroupIsNewestFirst() throws {
        let c = try makeContext()
        let all = [
            thread(c, "old", age: 100), thread(c, "pinned old", pinned: true, age: 500),
            thread(c, "new", age: 10), thread(c, "pinned new", pinned: true, age: 50),
        ]
        let s = ThreadListLogic.sections(from: all)
        #expect(s.pinned.map(\.title) == ["pinned new", "pinned old"])
        #expect(s.recent.map(\.title) == ["new", "old"])
    }

    @Test func recentsStopAtTheSidebarLimitButPinnedAreAllKept() throws {
        let c = try makeContext()
        var all = (0..<15).map { thread(c, "chat \($0)", age: Double($0)) }
        all += (0..<12).map { thread(c, "pin \($0)", pinned: true, age: 1000 + Double($0)) }
        let s = ThreadListLogic.sections(from: all)
        #expect(s.recent.count == ThreadListLogic.sidebarRecentLimit)
        #expect(s.recent.first?.title == "chat 0", "the newest stay")
        #expect(s.pinned.count == 12)
    }

    /// The Bots tab lists every bot, so its chat would be there twice.
    @Test func theChatOfABotIsNotInTheListsButSearchFindsIt() throws {
        let c = try makeContext()
        let plain = thread(c, "Trip to Lisbon", age: 10)
        let bot = thread(c, "Morning news", messages: ["Any news on ferries?"])
        let pinnedBot = thread(c, "Price watch", pinned: true)
        bot.agentID = "a"
        pinnedBot.agentID = "b"
        let all = [plain, bot, pinnedBot]
        let sections = ThreadListLogic.sections(from: all, recentLimit: nil, includesBots: false)
        #expect(sections.pinned.isEmpty)
        #expect(sections.recent.map(\.title) == ["Trip to Lisbon"])
        #expect(ThreadListLogic.sections(from: [bot], includesBots: false).isEmpty, "the list then says there are no chats")
        #expect(ThreadSearchLogic.results(in: all, query: "ferries").map(\.thread.title) == ["Morning news"])
        bot.isArchived = true
        #expect(ThreadListLogic.archived(from: all).map(\.title) == ["Morning news"], "archived chats of bots stay listed there")
    }

    @Test func titleFromFirstMessage() {
        #expect(ThreadListLogic.title(fromFirstMessage: "Hello\nsecond line") == "Hello")
        #expect(ThreadListLogic.title(fromFirstMessage: "   ") == "New chat")
        let long = String(repeating: "x", count: 80)
        #expect(ThreadListLogic.title(fromFirstMessage: long) == String(repeating: "x", count: 48) + "…")
    }

    @Test func renameTrimsTheProposedTitle() {
        #expect(ThreadListLogic.renamed("  ").isEmpty)
        #expect(ThreadListLogic.renamed(" New ") == "New")
    }

    @Test func theChatsTabListsEveryUnpinnedChatWhereTheSidebarStoppedAtTen() throws {
        let c = try makeContext()
        let all = (0..<15).map { thread(c, "chat \($0)", age: TimeInterval($0)) }
        let sidebar = ThreadListLogic.sections(from: all)
        let tab = ThreadListLogic.sections(from: all, recentLimit: nil)
        #expect(sidebar.recent.count == ThreadListLogic.sidebarRecentLimit)
        #expect(tab.recent.count == 15)
    }

    private var rowCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    private func day(_ calendar: Calendar, _ d: Int, hour: Int = 9, minute: Int = 41) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour, minute: minute))!
    }

    @Test func aChatRowShowsTheTimeToday() {
        let calendar = rowCalendar
        let label = ThreadListLogic.dateLabel(day(calendar, 10, hour: 9), now: day(calendar, 10, hour: 18), calendar: calendar)
        #expect(label == "09:41")
    }

    @Test func aChatRowShowsYesterdayThenTheWeekdayThenTheDate() {
        let calendar = rowCalendar
        let now = day(calendar, 10)
        let yesterday = ThreadListLogic.dateLabel(day(calendar, 9), now: now, calendar: calendar)
        let weekday = ThreadListLogic.dateLabel(day(calendar, 7), now: now, calendar: calendar)
        let older = ThreadListLogic.dateLabel(day(calendar, 3), now: now, calendar: calendar)
        #expect(yesterday == "Yesterday")
        #expect(weekday == "Mon")
        #expect(older == "3 Dec")
    }

    @Test func aChatRowCountsDaysFromTheGivenNowNotTheSystemClock() {
        let calendar = rowCalendar
        let now = day(calendar, 10)
        #expect(ThreadListLogic.dateLabel(day(calendar, 4), now: now, calendar: calendar) == "Fri")
        #expect(ThreadListLogic.dateLabel(day(calendar, 3), now: now, calendar: calendar) == "3 Dec")
        #expect(ThreadListLogic.dateLabel(day(calendar, 11), now: now, calendar: calendar) == "11 Dec", "a future date is not a weekday")
    }

    @Test func aChatFromAnotherYearShowsTheYear() {
        let calendar = rowCalendar
        let date = calendar.date(from: DateComponents(year: 2025, month: 12, day: 3))!
        #expect(ThreadListLogic.dateLabel(date, now: day(calendar, 10), calendar: calendar) == "3 Dec 2025")
    }

    @Test func underAYesterdayHeaderTheRowShowsTheTime() {
        let calendar = rowCalendar
        let now = day(calendar, 10)
        #expect(ThreadListLogic.dateLabel(day(calendar, 9), now: now, calendar: calendar, dayIsInHeader: true) == "09:41")
        #expect(ThreadListLogic.dateLabel(day(calendar, 7), now: now, calendar: calendar, dayIsInHeader: true) == "Mon")
    }

    @Test func chatsAreGroupedByDateNewestFirst() throws {
        let c = try makeContext()
        let calendar = rowCalendar
        func chat(_ title: String, _ year: Int, _ month: Int, _ dayOfMonth: Int) -> ThreadRecord {
            let t = ThreadRecord(title: title, createdAt: calendar.date(
                from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 9))!)
            c.insert(t)
            return t
        }
        let all = [
            chat("clock set back", 2026, 12, 11), chat("a", 2026, 12, 10), chat("b", 2026, 12, 9), chat("c", 2026, 12, 8),
            chat("d", 2026, 12, 3), chat("e", 2026, 12, 2), chat("f", 2026, 11, 10), chat("g", 2026, 11, 9),
            chat("h", 2025, 12, 31), chat("i", 2025, 1, 1),
        ]
        let groups = ThreadListLogic.dateGroups(of: all, now: day(calendar, 10), calendar: calendar)
        #expect(groups.map(\.title) == ["Today", "Yesterday", "Previous 7 Days", "Previous 30 Days", "November", "2025"])
        #expect(groups.map { $0.threads.map(\.title) } == [["clock set back", "a"], ["b"], ["c", "d"], ["e", "f"], ["g"], ["h", "i"]])
        #expect(Set(groups.map(\.id)).count == groups.count, "the list draws each header once")
        #expect(ThreadListLogic.dateGroups(of: [], now: day(calendar, 10), calendar: calendar).isEmpty)
    }

    @Test func anEmptyListSaysWhereArchivedChatsAre() {
        #expect(ThreadListLogic.emptyMessage(hasArchived: true).contains("Search"))
        #expect(!ThreadListLogic.emptyMessage(hasArchived: false).contains("Search"))
    }
}
