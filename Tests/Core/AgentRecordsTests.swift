import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentRecordsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theRecordsAreStoredAndReadBack() throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        context.insert(AgentMemoryItem(agentID: "a", scope: .user, kind: "fact", text: "Likes tea", source: .tidy, now: now))
        context.insert(AgentInstanceRun(agentID: "a", trigger: .schedule, scheduleID: "s", dueAt: now, modelRef: "m", now: now))
        context.insert(AgentScheduleRecord(
            agentID: "a", title: "Daily", prompt: "Look", rule: .daily(hour: 8, minute: 0), timeZoneID: "UTC", now: now))
        try context.save()
        let item = try #require(try context.fetch(FetchDescriptor<AgentMemoryItem>()).first)
        #expect(item.scope == .user && item.source == .tidy && item.isDirty && item.baseUpdatedAt == nil && !item.isLocalOnly)
        let run = try #require(try context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(run.trigger == .schedule && run.status == .running && run.failure == nil && run.dueAt == now && run.isDirty)
        let schedule = try #require(try context.fetch(FetchDescriptor<AgentScheduleRecord>()).first)
        #expect(schedule.rule == .daily(hour: 8, minute: 0) && schedule.isEnabled && schedule.activeFrom == now)
    }

    /// A newer app or server may write a word this version does not know. Each reads as the careful choice.
    @Test func anUnknownWordReadsAsTheCarefulChoice() {
        let item = AgentMemoryItem(agentID: "a", scope: .user, kind: "fact", text: "x", source: .user)
        item.scopeRaw = "team"
        item.sourceRaw = "import"
        #expect(item.scope == .agent && item.source == .agent)
        let run = AgentInstanceRun(agentID: "a", trigger: .schedule)
        run.triggerRaw = "webhook"
        run.statusRaw = "sleeping"
        run.errorCode = "cosmic_ray"
        #expect(run.trigger == .manual && run.status == .failed && run.failure == .other)
        let agent = AgentInstanceRecord(id: "a", name: "Bot")
        agent.statusRaw = "archived"
        #expect(agent.status == .paused)
    }

    @Test func aRunSaysWhyItFailedAndWhenItIsOver() {
        let run = AgentInstanceRun(agentID: "a", trigger: .manual)
        run.status = .failed
        run.failure = .toolRoundLimit
        #expect(run.statusRaw == "failed" && run.errorCode == "tool_round_limit" && run.failure == .toolRoundLimit)
        run.failure = nil
        #expect(run.errorCode == nil)
        #expect(AgentInstanceRunStatus.allCases.filter(\.isFinal) == [.done, .failed, .cancelled])
    }

    @Test func aScheduleKnowsItsNextTimeUnlessItCannotRun() throws {
        // 2027-01-15T08:00:00Z
        let schedule = AgentScheduleRecord(
            agentID: "a", title: "", prompt: "Look", rule: .interval(minutes: 60), timeZoneID: "UTC", now: now)
        #expect(schedule.nextDue(at: now) == now.addingTimeInterval(3_600))
        #expect(schedule.nextDue(at: now.addingTimeInterval(4_000)) == now.addingTimeInterval(3_600), "it waits to run")
        schedule.lastRunAt = now.addingTimeInterval(4_000)
        #expect(schedule.nextDue(at: now.addingTimeInterval(4_100)) == now.addingTimeInterval(7_200))

        schedule.isEnabled = false
        #expect(schedule.timing == nil && schedule.nextDue(at: now) == nil)
        schedule.isEnabled = true
        schedule.timeZoneID = "Mars/Olympus"
        #expect(schedule.timing == nil)
        schedule.timeZoneID = "UTC"
        schedule.ruleJSON = Data(#"{"kind":"lunar"}"#.utf8)
        #expect(schedule.rule == nil && schedule.timing == nil)
        schedule.rule = .daily(hour: 1, minute: 0)
        #expect(schedule.timing != nil)
        schedule.deletedAt = now
        #expect(schedule.timing == nil)
        schedule.rule = nil
        #expect(schedule.ruleJSON == nil)
    }

    @Test func theStatusOfAnAgentTravelsWithItsDocument() throws {
        func status(_ json: String) throws -> AgentStatus {
            try JSONDecoder().decode(AgentInstanceDTO.self, from: Data(json.utf8)).status
        }
        #expect(try status(#"{"id":"a","name":"Bot","config":{}}"#) == .active, "a server without the field")
        #expect(try status(#"{"id":"a","name":"Bot","config":{},"status":"paused"}"#) == .paused)
        #expect(try status(#"{"id":"a","name":"Bot","config":{},"status":"archived"}"#) == .paused)

        let agent = AgentInstanceRecord.make(from: AgentInstanceDTO(id: "a", name: "Bot", updatedAt: 1_000))
        agent.status = .paused
        agent.isDirty = true
        agent.merge(AgentInstanceDTO(id: "a", name: "Renamed", updatedAt: 2_000))
        #expect(agent.status == .paused && agent.name == "Renamed" && agent.isDirty)
    }
}
