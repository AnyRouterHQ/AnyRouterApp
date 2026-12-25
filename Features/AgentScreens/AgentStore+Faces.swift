import Foundation
import SwiftData

/// What the Bots screens read from the store beyond its records: faces, and what a bot does at this moment.
extension AgentStore {
    func avatar(of agent: AgentInstanceRecord) -> BotAvatar { BotAvatar(icon: agent.icon, id: agent.id) }

    /// The faces of the user's bots without this one, so a new face can differ from them.
    func faces(besides id: String?) -> [NamedFace] {
        agents.filter { $0.id != id }.map { NamedFace(name: $0.name, avatar: avatar(of: $0)) }
    }

    /// A form for a new bot, with a face that none of the others has.
    func newBotDraft() -> AgentDraft {
        var draft = newDraft()
        draft.icon = BotAvatar.free(besides: faces(besides: nil).map(\.avatar)).code
        return draft
    }

    /// The new bot and its first schedule, or neither: a time that cannot be is refused before anything is made. The
    /// schedule waits switched off until `turnOnSchedules`.
    func create(_ draft: AgentDraft, running rule: AgentScheduleRule?, now: Date = Date()) throws -> AgentInstanceRecord {
        if let rule, !rule.isValid(now: now) { throw AgentStoreError.scheduleInvalid }
        let agent = try create(draft, now: now)
        if let rule {
            var schedule = AgentScheduleDraft()
            (schedule.title, schedule.prompt, schedule.rule) = (agent.name, BotIdeaLogic.schedulePrompt, rule)
            schedule.isEnabled = false
            try addSchedule(schedule, for: agent.id, now: now)
        }
        return agent
    }

    // MARK: - Copy

    /// Another bot with the same setup and a face of its own. Its memory, runs and chat start empty, and its schedules
    /// start switched off: two bots on the same clock would cost twice before anybody asked for it.
    @discardableResult
    func duplicate(_ id: String, now: Date = Date()) throws -> AgentInstanceRecord {
        let original = try owned(id)
        var draft = AgentDraft(original)
        draft.name = AgentFormLogic.copyName(of: original.name, besides: agents.map(\.name))
        draft.icon = avatar(of: original).copy(besides: faces(besides: id).map(\.avatar)).code
        // The copy belongs to whoever makes it.
        draft.setup.sync = original.setup.sync && isSignedIn() && !belongsToAnotherAccount(id)
        let copy = try create(draft, now: now)
        // What the bot planned for itself belongs to the chat it was planned in, so the copy does not get it. Also not after the
        // user made it repeat: a copy would lose the mark, and its words would count as the user's.
        let chosen = schedules(for: id).filter { !AgentFollowUpLogic.isFollowUp($0.id) }
        for var schedule in chosen.compactMap({ AgentScheduleDraft($0) }) where schedule.rule.isValid(now: now) {
            schedule.isEnabled = false
            try addSchedule(schedule, for: copy.id, now: now)
        }
        return copy
    }

    /// The schedules of a bot that was just made. Its form saves them switched off, so the question about notifications does
    /// not come up over the form.
    func turnOnSchedules(of id: String, now: Date = Date()) throws {
        for schedule in schedules(for: id) where !schedule.isEnabled { try turnOn(schedule, now: now) }
    }

    /// A schedule that this version cannot read stays off.
    func turnOn(_ schedule: AgentScheduleRecord, now: Date = Date()) throws {
        guard var draft = AgentScheduleDraft(schedule) else { return }
        draft.isEnabled = true
        try updateSchedule(schedule, with: draft, now: now)
    }

    // MARK: - Now

    func status(of agent: AgentInstanceRecord) -> AgentListLogic.Status {
        AgentListLogic.status(
            isPaused: agent.status == .paused, isWaiting: waitingAgentIDs.contains(agent.id), lastRun: runs(for: agent.id).first,
            nextDue: nextDue(for: agent.id))
    }

    func row(for agent: AgentInstanceRecord, now: Date) -> AgentListLogic.Row {
        let runs = self.runs(for: agent.id), status = self.status(of: agent)
        let waiting = runs.first { $0.status == .waitingApproval && $0.agentTaskID == nil }
        return AgentListLogic.Row(
            id: agent.id, name: agent.name, status: status,
            line: AgentListLogic.line(
                status, question: waiting.flatMap(question), summary: runs.first?.summary, goal: agent.setup.goal, now: now),
            date: runs.first?.startedAt)
    }

    /// What a run that waits wants to do. A run of another device brings only what it said.
    func question(of run: AgentInstanceRun) -> String? {
        let step = run.messageID.flatMap(reply)?.toolSteps.last { $0.result == nil }
        return step.map { ToolRowLogic.title(for: $0) } ?? run.summary
    }

    /// What the bot does in a reply that is being written on this device now, nil when there is none.
    func liveMood(of id: String) -> BotMood? {
        liveReply(of: id).map { AgentListLogic.mood(ofReply: $0.content, steps: $0.toolSteps) }
    }

    /// Does not read the text of the reply, so a list that asks is not drawn again with every token.
    func isReplying(_ id: String) -> Bool { liveReply(of: id) != nil }

    private func liveReply(of id: String) -> MessageRecord? {
        LiveReplies.shared.ids.compactMap(reply).first { $0.thread?.agentID == id }
    }

    private func reply(_ id: UUID) -> MessageRecord? {
        fetch(#Predicate<MessageRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }
}
