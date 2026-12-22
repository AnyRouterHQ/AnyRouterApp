import Foundation
import Testing
@testable import AnyRouter

struct AgentScheduleTests {
    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    private func timing(
        _ rule: AgentScheduleRule, zone: String = "UTC", from: String = "2026-01-01T00:00:00Z", lastRun: String? = nil
    ) throws -> AgentScheduleTiming {
        let start = try date(from)
        return AgentScheduleTiming(
            rule: rule, timeZone: try #require(TimeZone(identifier: zone)), createdAt: start, activeFrom: start,
            lastRunAt: try lastRun.map { try date($0) })
    }

    // MARK: - Rules

    @Test func everyRuleRoundTripsThroughItsWireDocument() throws {
        let rules: [AgentScheduleRule] = [
            .once(Date(timeIntervalSince1970: 1_800_000_000)), .daily(hour: 8, minute: 5),
            .weekly(weekdays: [7, 1], hour: 9, minute: 0), .interval(minutes: 90),
        ]
        for rule in rules {
            #expect(try JSONDecoder().decode(AgentScheduleRule.self, from: JSONEncoder().encode(rule)) == rule)
        }
        let weekly = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(rules[2]))
        #expect(weekly == .object([
            "kind": .string("weekly"), "weekdays": .array([.number(1), .number(7)]), "hour": .number(9), "minute": .number(0),
        ]))
        let once = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(rules[0]))
        #expect(once == .object(["kind": .string("once"), "at": .number(1_800_000_000_000)]))
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(AgentScheduleRule.self, from: Data(#"{"kind":"lunar"}"#.utf8))
        }
    }

    @Test func aRuleTheServerRefusesIsNotValid() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(AgentScheduleRule.once(now.addingTimeInterval(1)).isValid(now: now))
        #expect(!AgentScheduleRule.once(now).isValid(now: now))
        #expect(AgentScheduleRule.daily(hour: 23, minute: 59).isValid(now: now))
        #expect(!AgentScheduleRule.daily(hour: 24, minute: 0).isValid(now: now))
        #expect(!AgentScheduleRule.daily(hour: 1, minute: 60).isValid(now: now))
        #expect(AgentScheduleRule.weekly(weekdays: [1, 7], hour: 0, minute: 0).isValid(now: now))
        #expect(!AgentScheduleRule.weekly(weekdays: [], hour: 0, minute: 0).isValid(now: now))
        #expect(!AgentScheduleRule.weekly(weekdays: [0], hour: 0, minute: 0).isValid(now: now))
        #expect(AgentScheduleRule.interval(minutes: 60).isValid(now: now))
        #expect(!AgentScheduleRule.interval(minutes: 59).isValid(now: now))
    }

    // MARK: - Slots

    @Test func aDailySlotFollowsTheClockOfItsOwnTimeZone() throws {
        let hanoi = try timing(.daily(hour: 8, minute: 0), zone: "Asia/Ho_Chi_Minh")
        #expect(try hanoi.nextSlot(after: date("2026-02-01T00:59:59Z")) == date("2026-02-01T01:00:00Z"))
        #expect(try hanoi.nextSlot(after: date("2026-02-01T01:00:00Z")) == date("2026-02-02T01:00:00Z"))
        #expect(try hanoi.dueSlot(at: date("2026-02-01T00:59:59Z")) == date("2026-01-31T01:00:00Z"))
    }

    @Test func aTimeTheSpringNightSkipsIsDueAtTheNextOneThatExists() throws {
        let newYork = try timing(.daily(hour: 2, minute: 30), zone: "America/New_York")
        let slot = try date("2026-03-08T07:00:00Z")
        #expect(try newYork.nextSlot(after: date("2026-03-08T06:00:00Z")) == slot)
        #expect(try newYork.dueSlot(at: date("2026-03-08T12:00:00Z")) == slot)
        #expect(try newYork.nextSlot(after: slot) == date("2026-03-09T06:30:00Z"))
    }

    @Test func aTimeThatHappensTwiceIsDueOnce() throws {
        let newYork = try timing(.daily(hour: 1, minute: 30), zone: "America/New_York")
        let first = try date("2026-11-01T05:30:00Z")
        #expect(try newYork.nextSlot(after: date("2026-11-01T04:00:00Z")) == first)
        #expect(try newYork.nextSlot(after: first) == date("2026-11-02T06:30:00Z"))
    }

    @Test func aWeeklySlotIsOnItsDaysOnly() throws {
        // 2026-02-02 is a Monday.
        let weekly = try timing(.weekly(weekdays: [1, 7], hour: 10, minute: 0))
        #expect(try weekly.nextSlot(after: date("2026-02-02T10:00:00Z")) == date("2026-02-08T10:00:00Z"))
        #expect(try weekly.nextSlot(after: date("2026-02-08T10:00:00Z")) == date("2026-02-09T10:00:00Z"))
        #expect(try weekly.dueSlot(at: date("2026-02-07T12:00:00Z")) == date("2026-02-02T10:00:00Z"))
        // The same weekday a week on, when today's slot has passed.
        let mondays = try timing(.weekly(weekdays: [1], hour: 10, minute: 0))
        #expect(try mondays.nextSlot(after: date("2026-02-02T11:00:00Z")) == date("2026-02-09T10:00:00Z"))
        #expect(try mondays.dueSlot(at: date("2026-02-09T09:00:00Z")) == date("2026-02-02T10:00:00Z"))
        #expect(try timing(.weekly(weekdays: [], hour: 10, minute: 0)).nextSlot(after: date("2026-02-02T00:00:00Z")) == nil)
    }

    @Test func anIntervalCountsFromTheTimeItWasMade() throws {
        let hourly = try timing(.interval(minutes: 90), from: "2026-02-01T00:10:00Z")
        #expect(try hourly.dueSlot(at: date("2026-02-01T01:39:59Z")) == nil, "the first slot is one interval on")
        #expect(try hourly.nextSlot(after: date("2026-02-01T00:10:00Z")) == date("2026-02-01T01:40:00Z"))
        #expect(try hourly.dueSlot(at: date("2026-02-01T03:15:00Z")) == date("2026-02-01T03:10:00Z"))
    }

    /// An hour at the least, whatever a document says: an interval of one minute would run the agent without end.
    @Test func anIntervalIsNeverShorterThanAnHour() throws {
        let fast = try timing(.interval(minutes: 1))
        #expect(try fast.nextSlot(after: date("2026-01-01T00:00:00Z")) == date("2026-01-01T01:00:00Z"))
    }

    @Test func aSingleTimeIsDueUntilItRan() throws {
        let once = try timing(.once(date("2026-02-01T08:00:00Z")))
        #expect(try once.nextSlot(after: date("2026-01-31T00:00:00Z")) == date("2026-02-01T08:00:00Z"))
        #expect(try once.dueSlot(at: date("2026-02-01T07:59:59Z")) == nil)
        #expect(try once.dueSlot(at: date("2026-02-03T00:00:00Z")) == date("2026-02-01T08:00:00Z"))
        #expect(try once.nextSlot(after: date("2026-02-01T08:00:00Z")) == nil)
        let ran = try timing(.once(date("2026-02-01T08:00:00Z")), lastRun: "2026-02-01T08:05:00Z")
        #expect(try ran.dueSlot(at: date("2026-02-03T00:00:00Z")) == nil)
    }

    @Test func slotsMissedWhileTheDeviceSleptRunOnce() throws {
        let asleep = try timing(.daily(hour: 8, minute: 0), lastRun: "2026-02-01T08:01:00Z")
        let morning = try date("2026-02-05T09:00:00Z")
        #expect(try asleep.dueSlot(at: morning) == date("2026-02-05T08:00:00Z"))
        var ran = asleep
        ran.lastRunAt = morning
        #expect(ran.dueSlot(at: morning.addingTimeInterval(60)) == nil, "the days before it do not come after")
        #expect(try ran.nextSlot(after: morning) == date("2026-02-06T08:00:00Z"))
    }

    @Test func aSlotFromBeforeTheScheduleWasOnIsNotDue() throws {
        let new = try timing(.daily(hour: 8, minute: 0), from: "2026-02-01T09:00:00Z")
        #expect(try new.dueSlot(at: date("2026-02-01T10:00:00Z")) == nil)
        #expect(try new.nextSlot(after: date("2026-01-01T00:00:00Z")) == date("2026-02-02T08:00:00Z"))
    }
}
