import Foundation
import SwiftData

/// The memory, schedules and runs of the agents one account saves: reads what changed on AnyRouter, then sends what changed
/// here. It runs after the agents themselves, for those the server has. An item changed on both sides keeps the later edit.
@MainActor
final class AgentPartsSyncer {
    /// Refusals in a row after which the rest of a kind waits for the next sync.
    static let maxRefusals = 3
    /// Runs kept for each agent, here and on the server.
    static let keptRuns = 200
    /// AnyRouter forgets which items were deleted: all but the newest 1,000 for each agent and for the shared ones, and each
    /// after 90 days. A device that may have missed one reads all of the memory and compares.
    static let keptDeletes = 1_000
    static let fullReadEvery: TimeInterval = 30 * 86_400

    private let client: AgentInstancesClient
    private let tokens: any TokenStoring
    private let context: ModelContext
    private let account: String
    /// The shared items belong to no agent, so the first one whose memory can be read carries them.
    private var hasSentShared = false
    /// An agent that this device has read before is still there, so AnyRouter has not dropped the shared items meanwhile.
    private var hasKnownAgent = false
    /// The last answer that said no. What it was about stays waiting on the device.
    private(set) var refusal: (any Error)?

    init(client: AgentInstancesClient, tokens: any TokenStoring, context: ModelContext, account: String) {
        self.client = client.acting(as: account)
        self.tokens = tokens
        self.context = context
        self.account = account
    }

    func run(for agents: [String], now: Date) async throws {
        hasKnownAgent = try agents.contains { try agentRecord($0)?.memoryListedAt != nil }
        for agent in agents {
            // Schedules go first: a run names the schedule it is for.
            try await exchange(
                pull: { try await self.pullSchedules(of: agent) },
                waiting: { try AgentParts.schedules(of: agent, in: self.context).filter(\.isDirty).map(\.id) },
                find: { try self.schedule($0) }, push: { try await self.pushSchedule($0, of: agent) })
            try await exchange(
                pull: { try await self.pullMemory(of: agent) },
                waiting: { try self.waitingMemory(of: agent) },
                find: { try self.item($0) }, push: { try await self.pushMemory($0, of: agent) })
            try await exchange(
                pull: { try await self.pullRuns(of: agent, now: now) },
                waiting: {
                    try AgentParts.runs(of: agent, in: self.context).filter(\.isDirty)
                        .sorted { $0.startedAt < $1.startedAt }.map(\.id)
                },
                find: { try self.storedRun($0) }, push: { try await self.pushRun($0, of: agent) })
        }
    }

    /// One kind of one agent. A refusal says nothing about the next agent: this one may just have been deleted. `push`
    /// returns false when the rest of the items have to wait too. One that is too large waits alone, until it is edited.
    private func exchange(
        pull: @MainActor () async throws -> Void, waiting: @MainActor () throws -> [String],
        find: @MainActor (String) throws -> (any AgentSaved)?, push: @MainActor (String) async throws -> Bool
    ) async throws {
        do {
            try await pull()
        } catch where AgentSyncer.isRefusal(error) {
            refusal = error
            return
        }
        var refused = 0
        for id in try waiting() {
            guard let record = try find(id), !record.isTooLarge else { continue }
            let edit = record.updatedAt
            do {
                guard try await push(id) else { return }
                refused = 0
            } catch let refusal as AgentRefused where refusal.code == .tooLarge {
                if let record = try find(id) { record.tooLargeEdit = edit }
            } catch where AgentSyncer.isRefusal(error) {
                refusal = error
                refused += 1
                if refused == Self.maxRefusals { return }
            }
        }
    }

    // MARK: - Memory

    private func item(_ id: String) throws -> AgentMemoryItem? {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.id == id })).first
    }

    private func waitingMemory(of agent: String) throws -> [String] {
        let withShared = !hasSentShared
        hasSentShared = true
        return try context.fetch(FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.isDirty })).filter { item in
            switch item.scope {
            case .agent: item.agentID == agent
            case .user: withShared && item.accountID == account && !item.isLocalOnly
            }
        }.map(\.id)
    }

    private func pullMemory(of agent: String) async throws {
        // A clock that was set back makes the last read one of the future.
        let age = try agentRecord(agent)?.memoryListedAt.map { abs($0.timeIntervalSinceNow) }
        if let age, age < Self.fullReadEvery {
            try await readMemory(of: agent, isFull: false)
            guard let deletes = try agentRecord(agent)?.memoryDeletes, deletes >= Self.keptDeletes else { return }
        }
        try await readMemory(of: agent, isFull: true)
    }

    /// Reads what changed since the last time, or everything. The place is kept after each page, so a read that stops goes on
    /// from there, and with it the count of deleted items: until a read gets to the end, AnyRouter may forget more of them.
    private func readMemory(of agent: String, isFull: Bool) async throws {
        guard var newest = try agentRecord(agent)?.memorySince else { return }
        let since = isFull ? nil : newest
        var listed: Set<String> = []
        var cursor: String?
        for _ in 0..<AgentInstancesClient.maxPages {
            let page = try await client.memory(of: agent, since: since, cursor: cursor, tokens: tokens)
            var deleted = 0
            for remote in page.items {
                try take(remote, from: agent)
                newest = max(newest, remote.updatedAt)
                if remote.deletedAt == nil { listed.insert(remote.id) } else { deleted += 1 }
            }
            guard let record = try agentRecord(agent) else { return }
            record.memorySince = newest
            record.memoryDeletes += deleted
            cursor = page.nextCursor
            if cursor == nil {
                if isFull { try compareMemory(of: agent, with: listed) }
                if isFull || record.memoryDeletes < Self.keptDeletes { record.memoryDeletes = 0 }
                return
            }
        }
    }

    /// `listed` is every item that AnyRouter has for the agent. One that it had and that is not there was deleted long ago. An
    /// edit that was not sent keeps its item. When all agents this device knew are gone, the shared items may have gone with
    /// the last of them, and those stay here.
    private func compareMemory(of agent: String, with listed: Set<String>) throws {
        if !hasKnownAgent { try AgentParts.keepSharedHere(of: account, except: listed, in: context) }
        for item in try context.fetch(FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.baseUpdatedAt != nil && !$0.isDirty }))
        where !listed.contains(item.id) && (item.scope == .agent ? item.agentID == agent : item.accountID == account) {
            context.delete(item)
        }
        try agentRecord(agent)?.memoryListedAt = Date()
    }

    private func take(_ remote: AgentMemoryDTO, from agent: String) throws {
        let isShared = remote.scope == AgentMemoryScope.user.rawValue
        guard let local = try item(remote.id) else {
            guard remote.deletedAt == nil else { return }
            let new = AgentMemoryItem(id: remote.id, agentID: agent, scope: .agent, kind: remote.kind, text: remote.text, source: .agent)
            write(remote, to: new, isShared: isShared)
            context.insert(new)
            return
        }
        // A shared item of this device, or of another account, is not this account's to change.
        guard local.scope == .agent || local.accountID == account else { return }
        guard remote.updatedAt > local.baseUpdatedAt ?? 0 else { return }
        // The server refuses an edit of a deleted item, so a delete wins over an edit made here.
        if remote.deletedAt != nil {
            context.delete(local)
            return
        }
        local.baseUpdatedAt = remote.updatedAt
        if local.isDirty, local.updatedAt > AgentInstanceClock.date(fromMillis: remote.updatedAt) { return }
        write(remote, to: local, isShared: isShared)
    }

    private func write(_ remote: AgentMemoryDTO, to item: AgentMemoryItem, isShared: Bool) {
        // Another device wrote this text, and AnyRouter does not say what it had read.
        if item.text != remote.text, item.readOutside == false { item.readOutside = nil }
        (item.scopeRaw, item.kind, item.text, item.sourceRaw) = (remote.scope, remote.kind, remote.text, remote.source)
        item.accountID = isShared ? account : nil
        item.createdAt = AgentInstanceClock.date(fromMillis: remote.createdAt)
        item.updatedAt = AgentInstanceClock.date(fromMillis: remote.updatedAt)
        (item.deletedAt, item.isDirty, item.isLocalOnly, item.baseUpdatedAt) = (nil, false, false, remote.updatedAt)
    }

    private func body(of item: AgentMemoryItem) -> AgentMemoryBody {
        AgentMemoryBody(scope: item.scopeRaw, kind: item.kind, text: item.text, source: item.sourceRaw)
    }

    private func pushMemory(_ id: String, of agent: String) async throws -> Bool {
        guard let waiting = try item(id), waiting.isDirty else { return true }
        if waiting.deletedAt != nil {
            try await forgivingAMissingOne { try await self.client.deleteMemory(id, of: agent, tokens: self.tokens) }
            if let gone = try item(id), gone.deletedAt != nil { context.delete(gone) }
            return true
        }
        let sent = body(of: waiting)
        let saved: AgentMemoryDTO
        do {
            saved = try await client.putMemory(id, sent, of: agent, tokens: tokens)
        } catch let refused as AgentRefused where refused.code == .itemDeleted {
            if let gone = try item(id) { context.delete(gone) }
            return true
        }
        guard let local = try item(id) else { return true }
        local.baseUpdatedAt = saved.updatedAt
        // An edit or a delete made while the request was out goes with the next sync.
        if local.deletedAt == nil, body(of: local) == sent {
            local.isDirty = false
            local.updatedAt = AgentInstanceClock.date(fromMillis: saved.updatedAt)
        }
        return true
    }

    // MARK: - Schedules

    private func schedule(_ id: String) throws -> AgentScheduleRecord? {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentScheduleRecord> { $0.id == id })).first
    }

    private func pullSchedules(of agent: String) async throws {
        let page = try await client.schedules(of: agent, tokens: tokens)
        for remote in page.items { try take(remote, from: agent) }
        // The page holds every schedule there is. One that the server had and that is not in it was deleted long ago.
        let listed = Set(page.items.map(\.id))
        for local in try AgentParts.schedules(of: agent, in: context)
        where local.baseUpdatedAt != nil && !local.isDirty && !listed.contains(local.id) { context.delete(local) }
    }

    private func take(_ remote: AgentScheduleDTO, from agent: String) throws {
        guard let local = try schedule(remote.id) else {
            guard remote.deletedAt == nil else { return }
            let new = AgentScheduleRecord(id: remote.id, agentID: agent, title: "", prompt: "", rule: nil, timeZoneID: remote.timezone)
            write(remote, to: new)
            new.activeFrom = new.updatedAt
            context.insert(new)
            return
        }
        guard remote.updatedAt > local.baseUpdatedAt ?? 0 else { return }
        if remote.deletedAt != nil {
            context.delete(local)
            return
        }
        local.baseUpdatedAt = remote.updatedAt
        // Whichever side is kept, a slot that ran on either device has run.
        local.lastRunAt = [local.lastRunAt, remote.lastRunAt.map(AgentInstanceClock.date(fromMillis:))].compactMap { $0 }.max()
        if local.isDirty, local.updatedAt > AgentInstanceClock.date(fromMillis: remote.updatedAt) { return }
        // As in `AgentStore.updateSchedule`: a new time, or switching it on, starts from the change.
        let isNewTime = remote.rule != local.ruleDocument || remote.timezone != local.timeZoneID
        let startsAgain = isNewTime || (remote.enabled && !local.isEnabled)
        write(remote, to: local)
        if startsAgain { local.activeFrom = local.updatedAt }
    }

    /// Everything but `activeFrom`, which the wire does not have.
    private func write(_ remote: AgentScheduleDTO, to local: AgentScheduleRecord) {
        (local.title, local.prompt, local.timeZoneID, local.isEnabled) = (remote.title, remote.prompt, remote.timezone, remote.enabled)
        local.ruleDocument = remote.rule
        local.lastRunAt = [local.lastRunAt, remote.lastRunAt.map(AgentInstanceClock.date(fromMillis:))].compactMap { $0 }.max()
        local.createdAt = AgentInstanceClock.date(fromMillis: remote.createdAt)
        local.updatedAt = AgentInstanceClock.date(fromMillis: remote.updatedAt)
        (local.deletedAt, local.isDirty, local.baseUpdatedAt) = (nil, false, remote.updatedAt)
    }

    /// Nil for a record without a rule, which no form and no server makes.
    private func body(of schedule: AgentScheduleRecord) -> AgentScheduleBody? {
        schedule.ruleDocument.map { rule in
            AgentScheduleBody(
                title: schedule.title, prompt: schedule.prompt, rule: rule, timezone: schedule.timeZoneID, enabled: schedule.isEnabled,
                lastRunAt: schedule.lastRunAt.map(AgentInstanceClock.millis(from:)))
        }
    }

    private func pushSchedule(_ id: String, of agent: String) async throws -> Bool {
        guard let waiting = try schedule(id), waiting.isDirty else { return true }
        if waiting.deletedAt != nil {
            try await forgivingAMissingOne { try await self.client.deleteSchedule(id, of: agent, tokens: self.tokens) }
            if let gone = try schedule(id), gone.deletedAt != nil { context.delete(gone) }
            return true
        }
        guard let sent = body(of: waiting) else { return true }
        let saved: AgentScheduleDTO
        do {
            saved = try await client.putSchedule(id, sent, of: agent, tokens: tokens)
        } catch let refused as AgentRefused where refused.code == .itemDeleted {
            if let gone = try self.schedule(id) { context.delete(gone) }
            return true
        }
        guard let local = try schedule(id) else { return true }
        local.baseUpdatedAt = saved.updatedAt
        // An interval counts from here, so every device has to use the server's time.
        local.createdAt = AgentInstanceClock.date(fromMillis: saved.createdAt)
        if local.deletedAt == nil, body(of: local) == sent {
            local.isDirty = false
            local.updatedAt = AgentInstanceClock.date(fromMillis: saved.updatedAt)
        }
        return true
    }

    // MARK: - Runs

    private func storedRun(_ id: String) throws -> AgentInstanceRun? {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentInstanceRun> { $0.id == id })).first
    }

    /// Reads back to the first page that has nothing new, and on to every run that is still open here: it may have ended
    /// since, however old it is. Nothing is taken from a read that fails half way, so the next one does not stop too early.
    private func pullRuns(of agent: String, now: Date) async throws {
        var open = Set(try AgentParts.runs(of: agent, in: context)
            .filter { !$0.status.isFinal && $0.isOnServer && !$0.isDirty }.map(\.id))
        var read: [AgentRunDTO] = []
        var cursor: String?
        for _ in 0..<AgentInstancesClient.maxPages {
            let page = try await client.runs(of: agent, cursor: cursor, tokens: tokens)
            let hasNew = try page.items.contains { try storedRun($0.id) == nil }
            read += page.items
            open.subtract(page.items.map(\.id))
            cursor = page.nextCursor
            if cursor == nil || (!hasNew && open.isEmpty) { break }
        }
        for remote in read { try take(remote, from: agent) }
        if cursor == nil {
            // AnyRouter drops old runs, but only after they have ended. A run of this device keeps its chat.
            for id in open {
                if let run = try storedRun(id), run.messageID == nil, !run.isDirty { context.delete(run) }
            }
        }
        try AgentParts.keepEndedRunsHere(of: agent, before: now.addingTimeInterval(-86_400), in: context)
        let all = try AgentParts.runs(of: agent, in: context).sorted { $0.startedAt > $1.startedAt }
        for old in all.dropFirst(Self.keptRuns) where old.status.isFinal && !old.isDirty { context.delete(old) }
    }

    private func take(_ remote: AgentRunDTO, from agent: String) throws {
        let known = try storedRun(remote.id)
        let run = known ?? AgentInstanceRun(
            id: remote.id, agentID: agent, trigger: .manual, scheduleID: remote.scheduleId,
            dueAt: remote.dueAt.map(AgentInstanceClock.date(fromMillis:)), modelRef: remote.modelRef,
            now: AgentInstanceClock.date(fromMillis: remote.startedAt))
        if known == nil {
            (run.triggerRaw, run.deviceID, run.deviceName) = (remote.trigger, remote.deviceId, remote.deviceName)
            run.isDirty = false
            context.insert(run)
        }
        run.isOnServer = true
        // What this device has to send about the run is newer than what the server has.
        guard !run.isDirty else { return }
        (run.statusRaw, run.summary, run.errorCode, run.toolCalls) = (remote.status, remote.summary, remote.errorCode, remote.toolCalls)
        (run.inputTokens, run.outputTokens, run.costUSD) = (remote.usage.input, remote.usage.output, remote.usage.costUsd)
        run.updatedAt = AgentInstanceClock.date(fromMillis: remote.updatedAt)
        run.endedAt = remote.endedAt.map(AgentInstanceClock.date(fromMillis:))
    }

    private func pushRun(_ id: String, of agent: String) async throws -> Bool {
        guard let waiting = try storedRun(id), waiting.isDirty else { return true }
        let isNew = !waiting.isOnServer
        if isNew {
            let schedule = waiting.scheduleID
            do {
                _ = try await client.startRun(waiting.start, of: agent, tokens: tokens)
                try storedRun(id)?.isOnServer = true
            } catch let refused as AgentRefused where refused.code == .runClaimed {
                // Both devices ran the slot, this one without a network. Its run stays in the history here, unless it has
                // not even started. A try that was cut short has cost something, so it stays too.
                guard let run = try storedRun(id) else { return true }
                let hasNotStarted = run.isReserved || (run.status == .failed && run.messageID == nil)
                if hasNotStarted, run.cutShort == 0 { context.delete(run) } else { run.isDirty = false }
                return true
            } catch let refused as AgentRefused where refused.code == .agentPaused || refused.code == .runLimit {
                // The server takes no run of this agent now. They go out once it is resumed, or on another day.
                return false
            } catch AnyRouterError.http(status: 404, message: let words) {
                // The schedule it was for has been deleted, so the server has no place for the run.
                guard let schedule, try self.schedule(schedule) == nil else {
                    throw AnyRouterError.http(status: 404, message: words)
                }
                try storedRun(id)?.isDirty = false
                return true
            }
        }
        guard let run = try storedRun(id) else { return true }
        let sent = run.updatedAt
        // A try that was cut short has cost something, and the next sync would read back that it cost nothing.
        if run.status != .running || !isNew || run.cutShort > 0 {
            do {
                _ = try await client.changeRun(id, run.change, of: agent, tokens: tokens)
            } catch let refused as AgentRefused where refused.code == .runFinal {
                // It had ended already. An ended run does not change.
            }
        }
        if let run = try storedRun(id), run.updatedAt == sent { run.isDirty = false }
        return true
    }

    // MARK: - Helpers

    private func agentRecord(_ id: String) throws -> AgentInstanceRecord? {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentInstanceRecord> { $0.id == id })).first
    }

    /// Reading the kind has just worked, so 404 on a delete means that the item is gone, not that the route is missing.
    private func forgivingAMissingOne(_ delete: @MainActor () async throws -> Void) async throws {
        do { try await delete() } catch AnyRouterError.http(status: 404, message: _) {}
    }
}

extension AgentInstanceRun {
    /// The request that claims the run on AnyRouter.
    var start: AgentRunStart {
        AgentRunStart(
            id: id, trigger: triggerRaw, scheduleId: scheduleID, dueAt: dueAt.map(AgentInstanceClock.millis(from:)),
            modelRef: modelRef, deviceId: deviceID, deviceName: deviceName)
    }

    fileprivate var change: AgentRunChange {
        AgentRunChange(
            status: statusRaw, summary: summary.map { AgentLimits.clip($0, to: AgentLimits.runSummaryLength) }, errorCode: errorCode,
            usage: AgentRunUsage(input: inputTokens, output: outputTokens, costUsd: costUSD), toolCalls: toolCalls)
    }
}
