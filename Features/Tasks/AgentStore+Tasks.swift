import Foundation
import SwiftData

/// A task that is about to start.
struct AgentTaskOrder: Equatable, Sendable {
    var agentID: String
    /// Nil takes the first words of `text`.
    var title: String?
    var text: String
    /// The reply of the bot that wrote `text`. Nil when the user did.
    var startedByMessageID: UUID?
}

/// The tasks of the bots: their records, and what Tasks shows of them. `AgentRunner` does the work.
extension AgentStore {
    /// Finished runs of the bots' own chats that Tasks lists.
    private static let endedRunsShown = 30

    // MARK: - Records

    /// The ones changed last come first. Nil gives those of every bot.
    func agentTasks(of agentID: String? = nil) -> [AgentTaskRecord] {
        fetch(#Predicate<AgentTaskRecord> { _ in true }, by: SortDescriptor(\.updatedAt, order: .reverse))
            .filter { agentID == nil || $0.agentID == agentID }
    }

    func agentTask(_ id: String) -> AgentTaskRecord? {
        fetch(#Predicate<AgentTaskRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    /// The tasks that a reply in the bot's chat started, in their order.
    func agentTasks(startedBy messageID: UUID) -> [AgentTaskRecord] {
        let id: UUID? = messageID
        return fetch(#Predicate<AgentTaskRecord> { $0.startedByMessageID == id }, by: SortDescriptor(\.createdAt))
    }

    func chat(ofAgentTask id: String) -> ThreadRecord? {
        let task: String? = id
        return fetch(#Predicate<ThreadRecord> { $0.agentTaskID == task }, by: SortDescriptor(\.createdAt)).first
    }

    /// The task with its empty chat. The runner starts the first run in the same turn.
    func addAgentTask(_ order: AgentTaskOrder, now: Date) throws -> (task: AgentTaskRecord, thread: ThreadRecord) {
        let agent = try owned(order.agentID)
        let title = order.title.flatMap { AgentTaskLogic.clean(.string($0), to: AgentTaskLogic.titleLength) }
        return try change { context in
            let task = AgentTaskRecord(
                agentID: agent.id, title: title ?? AgentTaskLogic.title(ofTask: order.text),
                startedByMessageID: order.startedByMessageID, now: now)
            let thread = ThreadRecord(title: task.title, createdAt: now, modelID: agent.modelRef ?? AppleFoundationEngine.modelID)
            thread.titleSource = .user
            (thread.agentID, thread.agentTaskID, thread.memoryOff) = (agent.id, task.id, true)
            context.insert(task)
            context.insert(thread)
            return (task, thread)
        }
    }

    /// Before each turn, so an edited bot goes on with its new setup.
    func prepareTurn(of task: AgentTaskRecord, in thread: ThreadRecord, now: Date) throws {
        let agent = try owned(task.agentID)
        try change { _ in
            thread.instructions = AgentPromptLogic.instructions(name: agent.name, setup: agent.setup) + "\n\n" + AgentTaskLogic.instructions
            task.updatedAt = now
        }
    }

    /// What the bot says about its task while it writes `replyID`.
    func update(_ taskID: String, with update: AgentTaskLogic.Update, from replyID: UUID) throws {
        guard let task = agentTask(taskID) else { throw AgentStoreError.notFound }
        try change { _ in
            if let steps = update.steps { task.steps = steps }
            if let flag = update.flag { (task.flag, task.question, task.flaggedReplyID) = (flag, update.question, replyID) }
            task.updatedAt = clock()
        }
    }

    /// The user looked at the result and has nothing to add.
    func acceptAgentTask(_ id: String) throws {
        guard let task = agentTask(id) else { throw AgentStoreError.notFound }
        try change { _ in (task.flag, task.question, task.flaggedReplyID) = (nil, nil, nil) }
    }

    /// What is done stays.
    func stopAgentTask(_ id: String, now: Date = Date()) throws {
        for run in runs(ofTask: id) where !run.status.isFinal { try stopRun(run.id, now: now) }
    }

    /// Deletes the task with its chat and what it made here. Its runs stay in the history of the bot.
    func deleteAgentTask(_ id: String, now: Date = Date()) throws {
        guard let task = agentTask(id) else { return }
        try stopAgentTask(id, now: now)
        let thread = chat(ofAgentTask: id)
        try change { context in
            if let thread { ThreadActions.delete(thread, in: context) }
            context.delete(task)
        }
    }

    /// Why the task cannot take another turn now, nil when it can.
    func occupation(ofTask id: String) -> AgentStoreError? {
        switch state(of: id) {
        case .needsApproval: .waitsForAnswer
        case .working: .busy
        default: nil
        }
    }

    // MARK: - State

    /// Newest first.
    private func runs(ofTask id: String) -> [AgentInstanceRun] {
        let task: String? = id
        return fetch(#Predicate<AgentInstanceRun> { $0.agentTaskID == task }, by: SortDescriptor(\.startedAt, order: .reverse))
    }

    private func newestReply(in thread: ThreadRecord?) -> MessageRecord? {
        thread?.messages.filter { $0.role == .assistant }.max { $0.createdAt < $1.createdAt }
    }

    func state(of taskID: String) -> AgentTaskState {
        guard let task = agentTask(taskID) else { return .stopped }
        return state(of: task, run: runs(ofTask: taskID).first, waiting: waitingReplies)
    }

    private func state(of task: AgentTaskRecord, run: AgentInstanceRun?, waiting: Set<UUID>) -> AgentTaskState {
        let reply = newestReply(in: chat(ofAgentTask: task.id))
        var facts = AgentTaskFacts(run: run?.status, failure: run?.failure)
        if let reply {
            facts.isLive = LiveReplies.shared.ids.contains(reply.id)
            facts.isWaiting = waiting.contains(reply.id)
            facts.isAnswered = reply.failure == nil
            facts.wasInterrupted = reply.failure?.kind == .interrupted
            if task.flaggedReplyID == reply.id { facts.flag = task.flag }
        }
        return AgentTaskLogic.state(facts)
    }

    /// A call of the task waits, and nothing shows its card yet.
    func isParked(_ taskID: String) -> Bool {
        guard let reply = newestReply(in: chat(ofAgentTask: taskID)) else { return false }
        return waitingReplies.contains(reply.id) && !LiveReplies.shared.ids.contains(reply.id)
    }

    /// The task that waits for the user when the bot's own chat does not.
    func waitingTask(of agentID: String) -> AgentTaskRecord? {
        waitingAgentIDs.contains(agentID) ? nil : agentTasks(of: agentID).first { state(of: $0.id) == .needsApproval }
    }

    // MARK: - On the pages of a bot

    /// Nil when the task of the run was deleted.
    func page(of run: AgentInstanceRun) -> AgentTaskItem.Target? {
        guard let id = run.agentTaskID else { return .chat(agentID: run.agentID) }
        return agentTask(id).map { .task($0.id) }
    }

    /// The run that keeps the bot's own chat busy. A task leaves it free, and Run Now with it.
    func runningInChat(of agentID: String) -> AgentInstanceRun? {
        runs(for: agentID).first { $0.status == .running && $0.agentTaskID == nil }
    }

    // MARK: - Rows

    func item(of task: AgentTaskRecord) -> AgentTaskItem { item(of: task, waiting: waitingReplies) }

    private func item(of task: AgentTaskRecord, waiting: Set<UUID>) -> AgentTaskItem {
        let run = runs(ofTask: task.id).first
        let state = self.state(of: task, run: run, waiting: waiting)
        let detail: String? = switch state {
        case .needsApproval: run.flatMap { question(of: $0) }
        case .needsInput: task.question
        case .failed: AgentRunTextLogic.shortReason(run?.failure ?? .other)
        case .done: run?.summary
        case .working, .review, .stopped, .appClosed: nil
        }
        let made = (chat(ofAgentTask: task.id)?.messages ?? []).flatMap(\.artifacts).sorted { $0.updatedAt > $1.updatedAt }
        return AgentTaskItem(
            id: task.id, target: .task(task.id), agentID: task.agentID, botName: botName(task.agentID), title: task.title,
            state: state, steps: task.steps, detail: detail, date: task.updatedAt,
            made: made.map {
                AgentTaskItem.Made(
                    artifactID: $0.localID, title: $0.title, kind: ArtifactListLogic.kindName($0.kind),
                    symbol: ArtifactListLogic.symbol($0.kind))
            })
    }

    /// Every task, and the runs that the bots do in their own chats: all that are open and the last ones that ended.
    var taskItems: [AgentTaskItem] {
        let waiting = waitingReplies
        var ended = 0
        let isInChat = #Predicate<AgentInstanceRun> { $0.agentTaskID == nil }
        let inChats: [AgentInstanceRun] = fetch(isInChat, by: SortDescriptor(\.startedAt, order: .reverse))
        let runs: [AgentInstanceRun] = inChats.filter { run in
            guard run.channelRequestID == nil else { return false }
            guard run.status.isFinal else { return !run.isReserved }
            ended += 1
            return ended <= Self.endedRunsShown
        }
        let tasks: [AgentTaskItem] = agentTasks().map { item(of: $0, waiting: waiting) }
        return tasks + runs.map { item(of: $0) }
    }

    private func item(of run: AgentInstanceRun) -> AgentTaskItem {
        let state: AgentTaskState = switch run.status {
        case .running: .working
        case .waitingApproval: .needsApproval
        case .done: .done
        case .cancelled: .stopped
        case .failed: .failed
        }
        let detail: String? = switch state {
        case .needsApproval: question(of: run)
        case .failed: AgentRunTextLogic.shortReason(run.failure ?? .other)
        default: run.isNothingNew ? AgentRunTextLogic.nothingNew : run.summary
        }
        let name = botName(run.agentID)
        let scheduled = run.scheduleID.flatMap(schedule)?.title ?? ""
        return AgentTaskItem(
            id: run.id, target: .chat(agentID: run.agentID), agentID: run.agentID, botName: name,
            title: scheduled.isEmpty ? name : "\(name): \(scheduled)", state: state, detail: detail, date: run.startedAt,
            isElsewhere: state == .needsApproval && run.messageID == nil)
    }

    /// What the badge of Tasks counts: the rows under Needs You, without making them.
    var tasksThatNeedTheUser: Int {
        let waiting = waitingReplies, status = AgentInstanceRunStatus.waitingApproval.rawValue
        let isWaiting = #Predicate<AgentInstanceRun> { $0.statusRaw == status }
        let waitingRuns: [AgentInstanceRun] = fetch(isWaiting, by: SortDescriptor(\.startedAt))
        let runs = waitingRuns.filter { $0.agentTaskID == nil && $0.channelRequestID == nil && $0.messageID != nil }
        let tasks = agentTasks().filter { task in
            let state = self.state(of: task, run: self.runs(ofTask: task.id).first, waiting: waiting)
            return AgentTaskLogic.group(state).needsAttention
        }
        return tasks.count + runs.count
    }

    /// What the bot is told about its tasks: the open ones, and those that ended in the last day.
    func taskNote(for agentID: String) -> String? {
        let waiting = waitingReplies, now = clock()
        let items = agentTasks(of: agentID).map { item(of: $0, waiting: waiting) }
        return AgentTaskLogic.note(items.filter { $0.group != .done || now.timeIntervalSince($0.date) < 86_400 })
    }
}
