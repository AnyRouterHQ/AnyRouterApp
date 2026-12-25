import Foundation
import OSLog
import SwiftData

/// What AnyRouter says when this device asks for the slot of a schedule.
enum AgentRunClaim: Equatable, Sendable {
    case claimed
    /// No answer, or nobody to ask. The run goes on: two devices without a network may both run a slot.
    case unknown
    /// Another device has the slot, or the schedule was deleted.
    case taken
    case paused, overLimit
    /// AnyRouter takes no more changes for a moment. It may still have given the slot to another device, so the slot waits.
    case later
}

/// What puts the chat and the schedule of a run back when it is cut short.
struct AgentRunCut: Equatable, Sendable {
    var question: UUID
    /// `lastRunAt` of the schedule before the run.
    var lastRunAt: Date?
}

/// The records of what an agent did: a run starts with a reply in the agent's chat and ends with it.
extension AgentStore {
    static let deviceKey = "agents.deviceID"
    private static let log = Logger(subsystem: "oneni.anyr.app", category: "agents")

    /// A random name of this device, so another one can tell whose run it is.
    var deviceID: String {
        if let known = hints?.string(forKey: Self.deviceKey) { return known }
        let new = UUID().uuidString.lowercased()
        hints?.set(new, forKey: Self.deviceKey)
        return new
    }

    // MARK: - For the screens

    /// Newest first. A run that has only its slot so far is not shown.
    func runs(for id: String) -> [AgentInstanceRun] {
        fetch(#Predicate<AgentInstanceRun> { $0.agentID == id }, by: SortDescriptor(\.startedAt, order: .reverse))
            .filter { !$0.isReserved || $0.status.isFinal }
    }

    /// False where nothing can run an agent, so "Run Now" shows as disabled.
    var canRunNow: Bool { startRun != nil }

    /// Returns when the run has started, and throws why it cannot. The run shows how it goes on.
    func runNow(_ id: String) async throws {
        guard try owned(id).status == .active else { throw AgentStoreError.paused }
        guard let startRun else { throw AgentStoreError.cannotRunYet }
        try await startRun(id)
    }

    /// Ends a run that is going or waits for an answer. A run that already ended stays as it is.
    func stopRun(_ runID: String, now: Date = Date()) throws {
        guard let run = run(runID) else { throw AgentStoreError.notFound }
        guard !run.status.isFinal else { return }
        try change { _ in
            run.status = .cancelled
            run.endedAt = now
            // A reply that is still being written says what it used when it ends.
            if let id = run.messageID, !LiveReplies.shared.ids.contains(id), let reply = message(id) { Self.count(reply, in: run) }
            Self.mark(run, now)
        }
        if let messageID = run.messageID { try endReply(messageID) }
    }

    func run(_ id: String) -> AgentInstanceRun? {
        fetch(#Predicate<AgentInstanceRun> { $0.id == id }, by: SortDescriptor(\.startedAt)).first
    }

    /// The run that wrote the reply or writes it now, nil for a reply that is not of a run.
    func run(writing messageID: UUID) -> AgentInstanceRun? {
        let id: UUID? = messageID
        return fetch(#Predicate<AgentInstanceRun> { $0.messageID == id }, by: SortDescriptor(\.startedAt)).first
    }

    /// What the run wrote in the agent's chat, nil when that is gone.
    func answer(of run: AgentInstanceRun) -> String? { run.messageID.flatMap(message)?.plainContent }

    /// Agents with a run that waits for an answer in a chat of this device. A run of another device is answered there.
    var agentsWaitingHere: Set<String> {
        Set(openRuns.filter { $0.status == .waitingApproval && $0.messageID != nil && $0.channelRequestID == nil }.map(\.agentID))
    }

    // MARK: - Replies

    /// The reply belongs to a run. It keeps to the rules of one also when the user opens the chat to answer it.
    func isRun(writing messageID: UUID) -> Bool { openRun(writing: messageID) != nil }

    /// What the agent of a chat adds to its replies, nil for a plain chat.
    func chatAgent(for thread: ThreadRecord) -> ChatAgent? {
        guard let id = thread.agentID, let record = agent(id) else { return nil }
        guard let taskID = thread.taskID else { return ChatAgent(store: self, id: id, setup: record.setup, taskID: thread.agentTaskID) }
        guard let task = self.task(taskID) else { return nil }
        var setup = record.setup
        setup.maxToolRounds = min(setup.maxToolRounds, ChannelLimits.toolRounds)
        return ChatAgent(store: self, id: id, setup: setup, work: ChannelWork(store: self, task: task))
    }

    /// The reply asked for something nobody was there to allow.
    func replyWaits(_ messageID: UUID, now: Date = Date()) {
        if let run = openRun(writing: messageID) { cuts[run.id] = nil }
        move(messageID, to: .waitingApproval, now)
    }

    func replyGoesOn(_ messageID: UUID, now: Date = Date()) {
        move(messageID, to: .running, now)
    }

    private func move(_ messageID: UUID, to status: AgentInstanceRunStatus, _ now: Date) {
        guard let run = openRun(writing: messageID), run.status != status else { return }
        try? change { _ in
            run.status = status
            Self.mark(run, now)
        }
    }

    /// The chat writes the reply again, so the run follows the new one.
    func replyReplaced(_ messageID: UUID, by new: UUID) {
        guard let run = openRun(writing: messageID) else { return }
        try? change { _ in run.messageID = new }
    }

    func replyEnded(_ messageID: UUID, stopped: Bool, now: Date = Date()) {
        guard let run = openRun(writing: messageID) else {
            countStopped(messageID, now)
            return
        }
        guard let cut = cuts.removeValue(forKey: run.id), stopped else {
            try? change { _ in settle(run, stopped: stopped, now) }
            return
        }
        // A slot gets one more try. After that the run says why it failed, so it is not paid for again and again.
        if run.scheduleID != nil, run.cutShort == 0 {
            try? takeBack(run, cut, now)
        } else {
            try? change { _ in
                settle(run, stopped: true, now)
                (run.status, run.failure) = (.failed, .outOfTime)
            }
        }
    }

    /// Stops a run whose time is over, or whose model may not go on now.
    func cutShort(_ runID: String, _ cut: AgentRunCut) {
        guard let messageID = run(runID)?.messageID, LiveReplies.shared.ids.contains(messageID) else { return }
        cuts[runID] = cut
        LiveReplies.shared.stop(messageID)
    }

    /// The chat and the agent's memory go back to where they were, and the slot waits for the next chance: half an answer
    /// helps nobody. What the try used stays counted.
    private func takeBack(_ run: AgentInstanceRun, _ cut: AgentRunCut, _ now: Date) throws {
        guard let messageID = run.messageID else { return }
        if let reply = message(messageID) { revertMemory(of: reply) }
        // The next try plans it again, under the id of its own reply.
        if let planned = schedule(AgentFollowUpLogic.id(for: messageID)), planned.deletedAt == nil {
            try deleteSchedule(planned, now: now)
        }
        try change { context in
            settle(run, stopped: true, now)
            for saved in stored(AgentRunRecord.self) where saved.messageID == messageID { context.delete(saved) }
            for id in [messageID, cut.question] {
                guard let gone = message(id) else { continue }
                gone.thread?.messages.removeAll { $0.id == id }
                context.delete(gone)
            }
            run.status = .running
            (run.messageID, run.endedAt, run.summary, run.errorCode) = (nil, nil, nil, nil)
            run.toolCalls = 0
            run.cutShort += 1
            // Dirty, because a run that AnyRouter has would come back from there without what this try cost.
            (run.isReserved, run.isDirty) = (true, true)
            run.scheduleID.flatMap(schedule)?.lastRunAt = cut.lastRunAt
        }
    }

    /// Undoes what the agent did to its memory in `reply`. What somebody changed since stays.
    private func revertMemory(of reply: MessageRecord) {
        let updates = reply.memoryUpdates
        func ids(_ outcome: MemoryUpdate.Outcome) -> Set<String> {
            Set(updates.filter { $0.outcome == outcome }.compactMap(\.agentItem?.id))
        }
        // Saved and removed by the same try: it was not there before, and it is gone.
        let passing = ids(.saved).intersection(ids(.removed))
        for update in updates.reversed() {
            guard let item = update.agentItem, !passing.contains(item.id) else { continue }
            switch update.outcome {
            case .removed:
                do {
                    try undo(item, text: update.text, wasRemoved: true)
                } catch {
                    Self.log.error("A memory that a run removed could not be put back: \(error.localizedDescription, privacy: .public)")
                }
            case .saved:
                guard let saved = memory(for: item.agentID).first(where: { $0.id == item.id }),
                    saved.text == update.text, saved.source != .user
                else { continue }
                try? deleteMemory(saved)
            case .alreadySaved, .refused, .undone: continue
            }
        }
    }

    /// Ends the replies that an agent about to be deleted is writing, or only those of its tasks in channels.
    func stopReplies(of id: String, inChannels: Bool = false) {
        guard let context, let threads = try? AgentParts.threads(of: id, in: context) else { return }
        let open = waitingReplies.union(LiveReplies.shared.ids)
        for message in threads.filter({ !inChannels || $0.taskID != nil }).flatMap(\.messages) where open.contains(message.id) {
            try? endReply(message.id)
        }
    }

    /// Another account signs in or out: what an agent writes now would go on with the wrong key.
    func stopLiveReplies() {
        for reply in LiveReplies.shared.ids.compactMap(message) where reply.thread?.agentID != nil {
            LiveReplies.shared.stop(reply.id)
        }
    }

    /// Stops a reply that is being written, or gives up one that waits for an answer.
    private func endReply(_ messageID: UUID) throws {
        if LiveReplies.shared.ids.contains(messageID) {
            LiveReplies.shared.stop(messageID)
            return
        }
        try change { context in
            for saved in stored(AgentRunRecord.self) where saved.messageID == messageID { context.delete(saved) }
            guard let reply = message(messageID) else { return }
            reply.failure = nil
            reply.toolSteps = reply.toolSteps.map { step in
                guard step.result == nil else { return step }
                var ended = step
                ended.result = ToolResult(
                    callID: step.call.id, name: step.call.name, text: ToolRowLogic.cancelledText, isError: true)
                return ended
            }
        }
    }

    /// Puts right what a closed app left behind: a run whose reply is no longer written has ended, one whose reply waits
    /// for an answer waits, a kept slot that a newer one replaced is given up, and a plan ends with the message it was for.
    func settleRuns(now: Date = Date()) {
        let live = LiveReplies.shared.ids, waiting = waitingReplies
        let left = openRuns.filter { run in
            guard let id = run.messageID, !live.contains(id) else {
                return run.isReserved && !isDue(run, now) || isPlanForNothing(run)
            }
            return !waiting.contains(id) || run.status != .waitingApproval
        }
        // What a view shows may be gone although no run is left over: all chats were deleted.
        guard !left.isEmpty else { return refresh() }
        try? change { context in
            for run in left {
                if let id = run.messageID {
                    if waiting.contains(id) {
                        run.status = .waitingApproval
                        Self.mark(run, now)
                    } else {
                        settle(run, stopped: message(id) == nil, now)
                    }
                } else if run.isReserved {
                    giveUp(run, in: context, now)
                } else {
                    (run.status, run.endedAt, run.updatedAt) = (.cancelled, now, now)
                }
            }
        }
    }

    /// The plan of a channel has no reply, and its request was deleted with the channel or with all chats.
    private func isPlanForNothing(_ run: AgentInstanceRun) -> Bool {
        run.messageID == nil && run.channelRequestID.map { request($0) == nil } == true
    }

    /// A kept slot that will not run. AnyRouter hears of the end when it has the run, and a try that cost something stays.
    private func giveUp(_ run: AgentInstanceRun, in context: ModelContext, _ now: Date) {
        guard run.isOnServer || run.cutShort > 0 else {
            context.delete(run)
            return
        }
        run.status = .cancelled
        run.endedAt = now
        Self.mark(run, now)
    }

    private func settle(_ run: AgentInstanceRun, stopped: Bool, _ now: Date) {
        let reply = run.messageID.flatMap(message)
        let setup = agent(run.agentID)?.setup ?? AgentConfig()
        let rounds = run.channelRequestID == nil ? setup.maxToolRounds : min(setup.maxToolRounds, ChannelLimits.toolRounds)
        let task = run.agentTaskID.flatMap(agentTask)
        let outcome = AgentRunOutcomeLogic.outcome(
            of: reply, stopped: stopped, maxToolRounds: rounds,
            asksUser: task?.flag != nil && task?.flaggedReplyID == run.messageID)
        run.status = outcome.status
        run.failure = outcome.failure
        run.isNothingNew = outcome.isNothingNew
        run.endedAt = now
        if let reply {
            run.summary = AgentRunOutcomeLogic.summary(of: reply.content)
            run.toolCalls = reply.toolSteps.count
            Self.count(reply, in: run)
        }
        Self.mark(run, now)
    }

    /// Adds what a reply used, on top of what a try that was cut short has used.
    private static func count(_ reply: MessageRecord, in run: AgentInstanceRun) {
        run.inputTokens += reply.metadata?.promptTokens ?? 0
        run.outputTokens += reply.metadata?.completionTokens ?? 0
        if let cost = reply.metadata?.costUSD, cost > 0 {
            run.costUSD = (run.costUSD ?? 0) + NSDecimalNumber(decimal: cost).doubleValue
        }
    }

    /// The user stopped the run while its reply was being written, and now the reply has ended.
    private func countStopped(_ messageID: UUID, _ now: Date) {
        guard let stopped = run(writing: messageID), let reply = message(messageID) else { return }
        try? change { _ in
            Self.count(reply, in: stopped)
            Self.mark(stopped, now)
        }
    }

    private static func mark(_ run: AgentInstanceRun, _ now: Date) {
        run.updatedAt = now
        run.isDirty = run.channelRequestID == nil
    }

    func thread(_ id: UUID) -> ThreadRecord? {
        fetch(#Predicate<ThreadRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    func message(_ id: UUID) -> MessageRecord? {
        fetch(#Predicate<MessageRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    private var openRuns: [AgentInstanceRun] {
        let (running, waiting) = (AgentInstanceRunStatus.running.rawValue, AgentInstanceRunStatus.waitingApproval.rawValue)
        return fetch(
            #Predicate<AgentInstanceRun> { $0.statusRaw == running || $0.statusRaw == waiting }, by: SortDescriptor(\.startedAt))
    }

    private func openRun(writing messageID: UUID) -> AgentInstanceRun? { openRuns.first { $0.messageID == messageID } }

    /// The replies that wait for the user's answer.
    var waitingReplies: Set<UUID> {
        Set(stored(AgentRunRecord.self).filter { $0.status == .awaitingApproval }.map(\.messageID))
    }

    // MARK: - For the runner

    /// Why the agent cannot take another run at this moment, nil when it can. A chat has one writer at a time.
    func occupation(of id: String) -> AgentStoreError? {
        guard let context, let threads = try? AgentParts.chats(of: id, in: context) else { return nil }
        let replies = Set(threads.flatMap(\.messages).map(\.id))
        if !replies.isDisjoint(with: waitingReplies) { return .waitsForAnswer }
        return replies.isDisjoint(with: LiveReplies.shared.ids) ? nil : .busy
    }

    /// The agent's limit when it has used it up: the runs of the last 24 hours, as AnyRouter counts them, and each try that
    /// was cut short, which cost as much.
    func reachedLimit(of record: AgentInstanceRecord, now: Date) -> Int? {
        let limit = min(record.setup.maxRunsPerDay, AgentLimits.runsPerDay)
        let (id, dayAgo) = (record.id, now.addingTimeInterval(-86_400))
        let recent = fetch(
            #Predicate<AgentInstanceRun> { $0.agentID == id && $0.startedAt > dayAgo }, by: SortDescriptor(\.startedAt))
        let tries = recent.reduce(0) { $0 + $1.cutShort + ($1.isReserved || $1.failure == .dailyLimit ? 0 : 1) }
        return tries >= limit ? limit : nil
    }

    /// The slots that wait to run, longest wait first. An agent of another account waits for its own.
    func dueRuns(at now: Date) -> [AgentDueRun] {
        agents.filter { $0.status == .active && accountBlock($0.id) == nil }.flatMap { agent in
            schedules(for: agent.id).compactMap { schedule in
                schedule.timing?.dueSlot(at: now).map {
                    AgentDueRun(agentID: agent.id, scheduleID: schedule.id, prompt: schedule.prompt, slot: $0)
                }
            }
        }.sorted { $0.slot < $1.slot }
    }

    func schedule(_ id: String) -> AgentScheduleRecord? {
        fetch(#Predicate<AgentScheduleRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    private func isDue(_ run: AgentInstanceRun, _ now: Date) -> Bool {
        run.scheduleID.flatMap(schedule)?.timing?.dueSlot(at: now) == run.dueAt
    }

    /// The run that already has the slot, kept from an earlier try.
    func reserved(for due: AgentDueRun) -> AgentInstanceRun? {
        openRuns.first { $0.isReserved && $0.scheduleID == due.scheduleID && $0.dueAt == due.slot }
    }

    /// Asks AnyRouter for the slot, so no other device of the user runs it too.
    func claim(_ start: AgentRunStart, of id: String, now: Date, waiting seconds: Double = 5) async -> AgentRunClaim {
        guard let record = agent(id), record.setup.sync, record.base != nil, let account = record.accountID, owner == account,
            let client, let tokens
        else { return .unknown }
        guard mayAsk(at: now) else { return .later }
        let isScheduleThere = start.scheduleId.flatMap(schedule)?.baseUpdatedAt != nil
        do {
            _ = try await withDeadline(seconds) { try await client.acting(as: account).startRun(start, of: id, tokens: tokens) }
            return .claimed
        } catch let refused as AgentRefused {
            return switch refused.code {
            case .runClaimed: .taken
            case .agentPaused: .paused
            case .runLimit: .overLimit
            default: .unknown
            }
        } catch AnyRouterError.http(status: 404, message: _) {
            return isScheduleThere ? .taken : .unknown
        } catch let limited as AgentRateLimited {
            if owner == account { leaveAlone(until: now.addingTimeInterval(limited.wait)) }
            return .later
        } catch {
            return .unknown
        }
    }

    /// Keeps the slot for `run`, which has not started. The next try takes it up again under the same id.
    func reserve(_ run: AgentInstanceRun, isOnServer: Bool) throws {
        try change { context in
            run.isReserved = true
            // AnyRouter does not know yet what a try that was cut short has cost.
            (run.isOnServer, run.isDirty) = (isOnServer, !isOnServer || run.cutShort > 0)
            context.insert(run)
        }
    }

    /// The run writes `messageID` now, and its slot is used.
    func begin(_ run: AgentInstanceRun, writing messageID: UUID, now: Date) throws {
        try change { context in
            if run.modelContext == nil { context.insert(run) }
            run.messageID = messageID
            run.isReserved = false
            (run.startedAt, run.updatedAt) = (now, now)
            use(run.scheduleID, run.dueAt)
        }
    }

    /// The slot belongs to somebody else, or may not run.
    func skip(_ due: AgentDueRun, now: Date) throws {
        let kept = reserved(for: due)
        try change { context in
            if let kept { giveUp(kept, in: context, now) }
            use(due.scheduleID, due.slot)
        }
    }

    /// Records that the slot could not run and why, so it does not fail quietly.
    func fail(_ run: AgentInstanceRun, _ failure: AgentRunFailure, now: Date) throws {
        try change { context in
            if run.modelContext == nil { context.insert(run) }
            run.status = .failed
            run.failure = failure
            run.isReserved = false
            (run.startedAt, run.endedAt) = (now, now)
            Self.mark(run, now)
            // AnyRouter takes no more runs today, so it is not asked to store that there was none.
            if failure == .dailyLimit, !run.isOnServer { run.isDirty = false }
            use(run.scheduleID, run.dueAt)
        }
    }

    /// The slot itself and not the time of the run: a device with a clock that is ahead would hold back all the others.
    private func use(_ scheduleID: String?, _ slot: Date?) {
        guard let slot, let schedule = scheduleID.flatMap(schedule) else { return }
        schedule.lastRunAt = slot
        schedule.isDirty = true
        (schedule.heldSlot, schedule.heldTools) = (nil, nil)
    }

    // MARK: - Slots that this device cannot run

    /// Leaves the slot to the user's other devices. Nothing is sent. No tools means that the model is missing.
    func hold(_ due: AgentDueRun, missing tools: [String]) throws {
        let names = tools.isEmpty ? nil : tools.joined(separator: ", ")
        guard let record = schedule(due.scheduleID), record.heldSlot != due.slot || record.heldTools != names else { return }
        try change { _ in (record.heldSlot, record.heldTools) = (due.slot, names) }
    }

    func isHeld(_ due: AgentDueRun) -> Bool { schedule(due.scheduleID)?.heldSlot == due.slot }

    /// What the schedule waits for on this device, nil when nothing holds it up.
    func heldText(of schedule: AgentScheduleRecord, now: Date = Date()) -> String? {
        guard let slot = schedule.heldSlot, AgentRunnerLogic.heldSlot(slot, of: schedule.timing, now: now) == .waits else { return nil }
        let isCloudModel = agent(schedule.agentID)?.modelRef.flatMap(AgentRunnerLogic.source) == .anyrouter
        return AgentScheduleTextLogic.held(tools: schedule.heldTools, needsSignIn: isCloudModel && !isSignedIn())
    }

    /// The held slots whose wait is over, for the runner to record. A slot that another device ran is let go here.
    func heldSlotsThatAreOver(at now: Date) -> [(due: AgentDueRun, failure: AgentRunFailure)] {
        var over: [(due: AgentDueRun, failure: AgentRunFailure)] = []
        for agent in agents where agent.status == .active && accountBlock(agent.id) == nil {
            for schedule in schedules(for: agent.id) {
                guard let slot = schedule.heldSlot else { continue }
                let end = AgentRunnerLogic.heldSlot(slot, of: schedule.timing, now: now)
                if end == .waits { continue }
                let scheduleID: String? = schedule.id
                let runs = fetch(#Predicate<AgentInstanceRun> { $0.scheduleID == scheduleID }, by: SortDescriptor(\.startedAt))
                if end == .isOver, !runs.contains(where: { $0.dueAt == slot && !$0.isReserved }) {
                    let due = AgentDueRun(agentID: agent.id, scheduleID: schedule.id, prompt: schedule.prompt, slot: slot)
                    over.append((due, schedule.heldTools == nil ? .modelUnavailable : .toolsUnavailable))
                } else {
                    try? change { _ in (schedule.heldSlot, schedule.heldTools) = (nil, nil) }
                }
            }
        }
        return over
    }

    // MARK: - Undo of what an agent remembered

    /// Undoes a change that a reply shows: a saved item goes, a deleted one is saved again as a new item.
    func undo(_ item: MemoryUpdate.AgentItem, text: String, wasRemoved: Bool) throws {
        if wasRemoved {
            do {
                let saved = try addMemory(
                    text, kind: item.kind, scope: item.isShared == true ? .user : .agent, source: item.source,
                    readOutside: item.readOutside, for: item.agentID)
                // The store of a message does not know who is signed in. No other account may see what this one shared.
                try change { _ in saved.accountID = item.accountID }
            } catch AgentStoreError.memoryDuplicate {
                // It is there already.
            }
        } else if let saved = memory(for: item.agentID).first(where: { $0.id == item.id }) {
            try deleteMemory(saved)
        }
    }

    /// The text as it was saved, nil when the item is gone.
    func edit(_ item: MemoryUpdate.AgentItem, text: String) throws -> String? {
        guard let saved = memory(for: item.agentID).first(where: { $0.id == item.id }) else { return nil }
        try editMemory(saved, text: text)
        return saved.text
    }
}
