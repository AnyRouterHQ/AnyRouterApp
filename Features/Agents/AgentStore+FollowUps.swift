import Foundation
import SwiftData

/// The follow-ups of the bots (`AgentFollowUpLogic`). Every limit on them is kept here, whatever a model was told or read.
extension AgentStore {
    /// Plans what the arguments say for the bot that writes `replyID`, and returns the answer of its tool.
    func planFollowUp(
        _ arguments: JSONValue, for agentID: String, from replyID: UUID, timeZone: TimeZone = .current
    ) throws -> String {
        let now = clock()
        guard try owned(agentID).status == .active else { throw BuiltInToolError("This bot is paused, so it plans nothing.") }
        // A follow-up that planned the next one could go on for good without the user.
        if let scheduleID = run(writing: replyID)?.scheduleID, AgentFollowUpLogic.isFollowUp(scheduleID) {
            throw BuiltInToolError("This run is a follow-up, so it plans no further one. Say what is still open.")
        }
        let id = AgentFollowUpLogic.id(for: replyID)
        guard schedule(id) == nil else { throw BuiltInToolError("This reply has planned a follow-up already.") }
        let order = try AgentFollowUpLogic.order(from: arguments, now: now, timeZone: timeZone)
        try pruneFollowUps(of: agentID, now: now)
        let open = schedules(for: agentID).count(where: { $0.isPlannedByBot && !$0.isSpentFollowUp(at: now) })
        guard open < AgentFollowUpLogic.mostOpen else {
            throw BuiltInToolError("\(AgentFollowUpLogic.mostOpen) follow-ups are planned already.")
        }
        var draft = AgentScheduleDraft()
        (draft.prompt, draft.rule, draft.timeZoneID) = (order.prompt, .once(order.date), timeZone.identifier)
        try addSchedule(draft, for: agentID, id: id, now: now)
        return "Planned for \(AgentFollowUpLogic.text(order.date, timeZone: timeZone)). The user sees it in this bot's schedules."
    }

    /// Removes the follow-ups that have had their time, so they do not use up the bot's schedules. One whose run is not over,
    /// or has not reached AnyRouter, stays: AnyRouter takes no run of a schedule that is gone.
    func pruneFollowUps(of agentID: String, now: Date = Date()) throws {
        let isSaved = agent(agentID)?.setup.sync == true
        let runs = fetch(#Predicate<AgentInstanceRun> { $0.agentID == agentID }, by: SortDescriptor(\.startedAt))
        let held = Set(runs.filter { !$0.status.isFinal || (isSaved && !$0.isOnServer && $0.isDirty) }.compactMap(\.scheduleID))
        for schedule in schedules(for: agentID) where schedule.isSpentFollowUp(at: now) && !held.contains(schedule.id) {
            try deleteSchedule(schedule, now: now)
        }
    }
}

extension AgentScheduleRecord {
    /// One time that the bot planned. A follow-up that the user made repeat is the user's schedule.
    var isPlannedByBot: Bool {
        if case .once = rule { return AgentFollowUpLogic.isFollowUp(id) }
        return false
    }

    func isSpentFollowUp(at now: Date) -> Bool {
        AgentFollowUpLogic.isFollowUp(id) && AgentFollowUpLogic.isSpent(rule, isEnabled: isEnabled, lastRunAt: lastRunAt, now: now)
    }
}
