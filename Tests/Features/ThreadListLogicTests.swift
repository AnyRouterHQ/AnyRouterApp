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
}
