import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The run records that a closed app leaves behind, and the slots that wait.
@MainActor
struct AgentRunRecordsTests {
    private func record(_ id: String, in rig: AgentRig, of agent: AgentInstanceRecord, writing message: UUID? = nil) -> AgentInstanceRun {
        let run = AgentInstanceRun(id: id, agentID: agent.id, trigger: .manual, now: rig.now)
        run.messageID = message
        rig.context.insert(run)
        return run
    }

    private func reply(_ text: String, in rig: AgentRig) -> MessageRecord {
        let message = MessageRecord(role: .assistant, content: text)
        rig.context.insert(message)
        return message
    }

    @Test func aRunWhoseReplyIsNoLongerWrittenHasEnded() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let answered = record("answered", in: rig, of: agent, writing: reply("Two stories.", in: rig).id)
        let cut = reply("Two", in: rig)
        cut.failure = ReplyFailure(kind: .interrupted, detail: "The app closed.")
        let interrupted = record("interrupted", in: rig, of: agent, writing: cut.id)
        let deleted = record("deleted", in: rig, of: agent, writing: UUID())
        let asking = reply("", in: rig)
        let waits = record("waits", in: rig, of: agent, writing: asking.id)
        let question = AgentRunRecord(threadID: UUID(), messageID: asking.id, modelID: "apple/foundation")
        question.enter(.awaitingApproval, at: .approve)
        rig.context.insert(question)
        rig.store.settleRuns(now: rig.now)
        #expect(answered.status == .done && answered.summary == "Two stories." && answered.endedAt == rig.now)
        #expect(interrupted.status == .failed && interrupted.failure == .other)
        #expect(deleted.status == .cancelled && deleted.summary == nil)
        #expect(waits.status == .waitingApproval && rig.store.waitingAgentIDs == [agent.id])
        waits.isDirty = false
        rig.store.settleRuns(now: rig.now)
        #expect(!waits.isDirty, "nothing changed, so nothing is sent")
    }

    @Test func aKeptSlotThatANewerOneReplacedIsGivenUp() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += 3_600
        let due = try #require(rig.store.dueRuns(at: rig.now).first)
        for (id, isOnServer) in [("here", false), ("there", true), ("paid", false)] {
            let run = AgentInstanceRun(id: id, agentID: agent.id, trigger: .schedule, scheduleID: schedule.id, dueAt: due.slot)
            run.cutShort = id == "paid" ? 1 : 0
            try rig.store.reserve(run, isOnServer: isOnServer)
        }
        rig.store.settleRuns(now: rig.now)
        #expect(rig.store.reserved(for: due) != nil && rig.store.runs(for: agent.id).isEmpty)
        rig.now += 3_600
        rig.store.settleRuns(now: rig.now)
        #expect(rig.store.reserved(for: due) == nil && rig.store.run("here") == nil)
        let there = try #require(rig.store.run("there"))
        #expect(there.status == .cancelled && there.isDirty, "AnyRouter has it, so it hears that it is over")
        #expect(rig.store.run("paid")?.status == .cancelled, "a try that cost something stays in the history")
    }

    @Test func aSlotOfAnotherDeviceKeepsWhatATryHereHasCost() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.setup.maxRunsPerDay = 1 }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += 3_600
        let due = try #require(rig.store.dueRuns(at: rig.now).first)
        let run = AgentInstanceRun(agentID: agent.id, trigger: .schedule, scheduleID: schedule.id, dueAt: due.slot, now: rig.now)
        run.cutShort = 1
        try rig.store.reserve(run, isOnServer: false)
        try rig.store.skip(due, now: rig.now)
        #expect(run.status == .cancelled && schedule.lastRunAt == due.slot)
        #expect(rig.store.reachedLimit(of: agent, now: rig.now) == 1)
    }

    @Test func theDeviceKeepsItsName() async throws {
        let rig = try await AgentRig()
        #expect(rig.store.deviceID == rig.store.deviceID && !rig.store.deviceID.isEmpty)
    }

    @Test func onlyARunThatIsWritingCanBeCutShort() async throws {
        let rig = try await AgentRig()
        let run = record("answered", in: rig, of: try rig.makeAgent(), writing: reply("Two stories.", in: rig).id)
        for id in ["nothing", run.id] { rig.store.cutShort(id, AgentRunCut(question: UUID())) }
        #expect(rig.store.cuts.isEmpty && run.status == .running)
    }
}
