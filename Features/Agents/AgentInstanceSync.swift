import Foundation
import SwiftData

/// What a sync needs to know about one local `AgentInstanceRecord`, without SwiftData.
struct AgentInstanceSync: Equatable, Sendable, Identifiable {
    var id: String
    /// `updatedAt` of the server's document this record last held. Nil until the agent has reached the server.
    var baseUpdatedAt: Int64?
    var isDirty = false
    /// "Save to AnyRouter" is off, or the agent is not of the signed-in account: a listing changes nothing here, and a copy
    /// on the server is not read back.
    var isOff = false
    /// Non-nil while a local delete is waiting to reach the server; the value is the delete time.
    var deletedAt: Int64? = nil
}

/// What a listing says to do before the local changes are pushed.
struct AgentInstancePlan: Equatable, Sendable {
    /// Read in full, then merge into the local record.
    var toFetch: [String] = []
    /// Not in the listing. The list is ordered by time and moves while it is paged, so a missing agent is asked for by
    /// id. Only one that a whole listing lacks and that then answers 404 is gone.
    var toConfirm: [String] = []
    /// Deleted here before the server ever had it: nothing to ask.
    var toPurge: [String] = []
}

/// Compares the summaries of `GET /agent/instances` with the local records. No networking, no SwiftData. Whether the
/// server's copy moved on is judged by the server's clock alone, so a phone with a wrong clock loses nothing.
enum AgentInstanceMerge {
    /// `isComplete` is false when the paging stopped before the last page. An agent missing from half a list says nothing.
    static func plan(remote: [AgentInstanceSummary], isComplete: Bool, local: [AgentInstanceSync]) -> AgentInstancePlan {
        var plan = AgentInstancePlan()
        let states = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var listed: Set<String> = []
        for summary in remote where listed.insert(summary.id).inserted {
            guard let state = states[summary.id] else {
                plan.toFetch.append(summary.id)
                continue
            }
            if state.isOff { continue }
            let movedOn = summary.updatedAt > (state.baseUpdatedAt ?? 0)
            if let deletedAt = state.deletedAt {
                // Changed on another device after it was deleted here: the change wins. Otherwise the delete goes out.
                if state.baseUpdatedAt != nil, movedOn, summary.updatedAt > deletedAt { plan.toFetch.append(summary.id) }
            } else if movedOn {
                plan.toFetch.append(summary.id)
            }
        }
        for state in local where isComplete && !state.isOff && !listed.contains(state.id) {
            if state.baseUpdatedAt == nil {
                if state.deletedAt != nil { plan.toPurge.append(state.id) }
            } else if !state.isDirty, state.deletedAt == nil {
                plan.toConfirm.append(state.id)
            }
        }
        return plan
    }
}

/// One exchange with AnyRouter for one account: reads what changed there, merges it in, then pushes what changed here.
/// Agents of another account, and agents of this device only, are never read, sent or removed.
@MainActor
struct AgentSyncer {
    let client: AgentInstancesClient
    let tokens: any TokenStoring
    let context: ModelContext
    let account: String

    init(client: AgentInstancesClient, tokens: any TokenStoring, context: ModelContext, account: String) {
        self.client = client.acting(as: account)
        self.tokens = tokens
        self.context = context
        self.account = account
    }

    /// Whatever was read or sent before a failure is kept.
    func run(now: Date = Date()) async throws {
        var failure: (any Error)?
        do { try await exchange(now: now) } catch { failure = error }
        try context.save()
        if let failure { throw failure }
    }

    /// The server answered and said no to this one request. No network, no session and "too many requests" are not that:
    /// they stop the exchange.
    static func isRefusal(_ error: any Error) -> Bool {
        switch error {
        case is AgentRefused, AnyRouterError.http, AnyRouterError.badResponse: true
        default: false
        }
    }

    /// An answer that refuses one agent does not stop the others; the last refusal is thrown at the end. What was not sent
    /// stays waiting on the device.
    private func exchange(now: Date) async throws {
        var refusal: (any Error)?
        let listing = try await list()
        let plan = AgentInstanceMerge.plan(remote: listing.items, isComplete: listing.isComplete, local: try states())
        for record in try records() where plan.toPurge.contains(record.id) { try remove(record) }
        var unread: Set<String> = []
        var onServer = Set(listing.items.map(\.id) + plan.toConfirm)
        for id in plan.toFetch + plan.toConfirm {
            do {
                if try await fetch(id) { continue }
                if plan.toConfirm.contains(id) {
                    try takeDelete(of: id)
                    onServer.remove(id)
                } else {
                    // The list had it a moment ago. The next one tells whether it is gone.
                    unread.insert(id)
                }
            } catch where Self.isRefusal(error) {
                unread.insert(id)
                refusal = error
            }
        }
        // An agent whose newer copy could not be read is not pushed: the push would replace what was not seen.
        var hasNone = listing.isComplete && onServer.isEmpty
        let waiting = try records().filter(isWaiting).map(\.id)
        for id in waiting where !unread.contains(id) {
            let edit = try stored(id)?.updatedAt
            do {
                try await push(id)
            } catch let refused as AgentRefused where refused.code == .tooLarge {
                try stored(id)?.tooLargeEdit = edit
            } catch where Self.isRefusal(error) {
                refusal = error
            }
            if try stored(id)?.base != nil { onServer.insert(id) } else { onServer.remove(id) }
            if listing.isComplete, onServer.isEmpty { hasNone = true }
        }
        if hasNone { try AgentParts.keepSharedHere(of: account, in: context) }
        // Only agents the server was seen to have: for another one its parts would answer 404, as an older server does.
        let seen = Set(listing.items.map(\.id) + plan.toConfirm + waiting).subtracting(unread)
        let saved = try records().filter { $0.deletedAt == nil && $0.setup.sync && $0.base != nil && seen.contains($0.id) }
        let parts = AgentPartsSyncer(client: client, tokens: tokens, context: context, account: account)
        try await parts.run(for: saved.map(\.id), now: now)
        if let refusal = refusal ?? parts.refusal { throw refusal }
    }

    private func list() async throws -> (items: [AgentInstanceSummary], isComplete: Bool) {
        var all: [AgentInstanceSummary] = []
        var cursor: String?
        for _ in 0..<AgentInstancesClient.maxPages {
            let page = try await client.list(cursor: cursor, tokens: tokens)
            all.append(contentsOf: page.items)
            cursor = page.nextCursor
            if cursor == nil { return (all, true) }
        }
        return (all, false)
    }

    /// The agents of this account.
    private func records() throws -> [AgentInstanceRecord] {
        let owner: String? = account
        return try context.fetch(FetchDescriptor(predicate: #Predicate<AgentInstanceRecord> { $0.accountID == owner }))
    }

    private func stored(_ id: String) throws -> AgentInstanceRecord? { try records().first { $0.id == id } }

    private func remove(_ record: AgentInstanceRecord) throws {
        // Deleted on another device while it works here: its reply would go on without the rules and the files of the bot.
        AgentStore(context: context).stopReplies(of: record.id)
        try AgentParts.remove(of: record.id, in: context)
        context.delete(record)
    }

    private func states() throws -> [AgentInstanceSync] {
        try context.fetch(FetchDescriptor<AgentInstanceRecord>()).map { record in
            AgentInstanceSync(
                id: record.id, baseUpdatedAt: record.base?.updatedAt, isDirty: record.isDirty,
                isOff: record.accountID != account || (record.deletedAt == nil && !record.setup.sync),
                deletedAt: record.deletedAt.map { AgentInstanceClock.millis(from: $0) })
        }
    }

    /// With saving off only a delete is sent: it holds nothing but an id the server already has.
    private func isWaiting(_ record: AgentInstanceRecord) -> Bool {
        record.deletedAt != nil || record.isCopyDeletionPending || (record.isDirty && record.setup.sync && !record.isTooLarge)
    }

    /// Reads one agent in full and merges it. The record is looked up after the answer, so an edit or a delete made
    /// while the request was out counts. False when the server says that it has no such agent; nothing changes then.
    private func fetch(_ id: String) async throws -> Bool {
        let remote: AgentInstanceDTO
        do {
            remote = try await client.get(id: id, tokens: tokens)
        } catch AnyRouterError.http(status: 404, message: _) {
            return false
        }
        guard let record = try stored(id) else {
            let record = AgentInstanceRecord.make(from: remote)
            record.accountID = account
            record.keepSaving()
            context.insert(record)
            return true
        }
        if let deletedAt = record.deletedAt {
            guard remote.updatedAt > AgentInstanceClock.millis(from: deletedAt) else { return true }
            record.deletedAt = nil
        }
        // Saving was switched off while the answer was on its way: the server's copy no longer counts here.
        guard record.setup.sync else { return true }
        if record.base?.createdAt != remote.createdAt {
            // It was deleted and another device made it again, so AnyRouter lost the parts it had from here.
            if record.base != nil { try AgentParts.forgetParts(of: record, in: context) }
            try AgentParts.keepEndedRunsHere(of: id, before: AgentInstanceClock.date(fromMillis: remote.createdAt), in: context)
        }
        record.merge(remote)
        record.keepSaving()
        return true
    }

    /// Deleted on another device. The agent goes here too, unless it or a part of it holds something AnyRouter never got:
    /// then it stays, and the next push creates it again.
    private func takeDelete(of id: String) throws {
        guard let record = try stored(id) else { return }
        if try record.isDirty || AgentParts.hasUnsent(of: id, in: context) {
            try AgentParts.forgetServer(of: record, in: context)
        } else {
            try remove(record)
        }
    }

    /// Sends one agent's waiting change. Every answer merges against what was sent, so an edit made while the request was
    /// out stays and stays dirty. The record is looked up again after each answer: it may be gone.
    private func push(_ id: String) async throws {
        guard let waiting = try stored(id), isWaiting(waiting) else { return }
        if waiting.deletedAt != nil || waiting.isCopyDeletionPending {
            do {
                try await client.delete(id: id, tokens: tokens)
            } catch AnyRouterError.http(status: 404, message: _) {
                // Already gone on the server.
            }
            guard let record = try stored(id) else { return }
            if record.deletedAt != nil { try remove(record) } else { try AgentParts.forgetServer(of: record, in: context) }
            return
        }
        if waiting.base == nil {
            let sent = waiting.makeDTO()
            try AgentParts.keepEndedRunsHere(of: id, in: context)
            let saved = try await client.create(sent, tokens: tokens)
            // A retried create answers with the row the first try made. It may lack edits made since, so they stay dirty.
            try stored(id)?.merge(saved, base: saved.hasSameContent(as: sent) ? sent : saved)
        }
        do {
            try await update(id)
        } catch let conflict as AgentRefused where conflict.code == .agentConflict {
            // Another device was faster. Its change is merged in, and the result goes out once; a second conflict in the
            // same moment waits for the next sync.
            _ = try await fetch(id)
            try await update(id)
        }
    }

    private func update(_ id: String) async throws {
        guard let changed = try stored(id), changed.isDirty, changed.deletedAt == nil, changed.setup.sync else { return }
        let sent = changed.makeDTO()
        do {
            let saved = try await client.update(
                id: id, patch: sent, baseUpdatedAt: changed.base?.updatedAt, tokens: tokens)
            try stored(id)?.merge(saved, base: sent)
        } catch AnyRouterError.http(status: 404, message: _) {
            // Deleted on another device while it was edited here. The edit keeps the agent: the next sync creates it again.
            if let record = try stored(id) { try AgentParts.forgetServer(of: record, in: context) }
        }
    }
}

private extension AgentInstanceRecord {
    /// The switch belongs to this device. A document from elsewhere that says "off" does not turn it off here.
    func keepSaving() {
        if !setup.sync { setup.sync = true }
    }
}

/// What the device keeps for an agent beside its own record.
@MainActor
enum AgentParts {
    static func memory(of id: String, in context: ModelContext) throws -> [AgentMemoryItem] {
        let owner: String? = id
        return try context.fetch(FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.agentID == owner }))
    }

    static func runs(of id: String, in context: ModelContext) throws -> [AgentInstanceRun] {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentInstanceRun> { $0.agentID == id }))
    }

    static func schedules(of id: String, in context: ModelContext) throws -> [AgentScheduleRecord] {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AgentScheduleRecord> { $0.agentID == id }))
    }

    static func threads(of id: String, in context: ModelContext) throws -> [ThreadRecord] {
        let owner: String? = id
        return try context.fetch(FetchDescriptor(predicate: #Predicate<ThreadRecord> { $0.agentID == owner }))
    }

    /// The chats that the user has with the agent, without those of a channel and of its tasks.
    static func chats(of id: String, in context: ModelContext) throws -> [ThreadRecord] {
        try threads(of: id, in: context).filter(\.isListed)
    }

    /// Whether the agent has a memory item, a schedule or a run that AnyRouter never got in its present form. A shared item
    /// does not count: it outlives the agent.
    static func hasUnsent(of id: String, in context: ModelContext) throws -> Bool {
        for item in try memory(of: id, in: context) where item.scope == .agent && (item.isDirty || item.baseUpdatedAt == nil) {
            return true
        }
        for schedule in try schedules(of: id, in: context) where schedule.isDirty || schedule.baseUpdatedAt == nil { return true }
        for run in try runs(of: id, in: context) where run.isDirty { return true }
        return false
    }

    /// AnyRouter deletes the shared items with an account's last agent. What this device has of them stays on it, and is not
    /// sent again with a later agent. `listed` are items that AnyRouter does have.
    static func keepSharedHere(of account: String, except listed: Set<String> = [], in context: ModelContext) throws {
        let owner: String? = account
        for item in try context.fetch(FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.accountID == owner }))
        where item.scope == .user && item.baseUpdatedAt != nil && !listed.contains(item.id) {
            if item.deletedAt != nil {
                context.delete(item)
            } else {
                (item.baseUpdatedAt, item.isDirty, item.isLocalOnly) = (nil, true, true)
            }
        }
    }

    /// Notes in front of an earlier question are sent again with every later one, so an item that is changed or deleted
    /// leaves the questions too.
    static func dropFromPrompts(_ text: String, in context: ModelContext) throws {
        let line = AgentMemoryLogic.line(text)
        for thread in try context.fetch(FetchDescriptor(predicate: #Predicate<ThreadRecord> { $0.agentID != nil })) {
            for message in thread.messages where message.injectedContext?.contains(line) == true { message.injectedContext = nil }
        }
    }

    /// Removes an agent's memory, runs, schedules and files. Its chat and those of its tasks stay as plain chats, and an item it shared with the
    /// other agents stays theirs. AnyRouter drops its own copies when the agent is deleted there.
    static func remove(of id: String, in context: ModelContext) throws {
        for item in try memory(of: id, in: context) {
            if item.scope == .user { item.agentID = nil } else { context.delete(item) }
        }
        for run in try runs(of: id, in: context) { context.delete(run) }
        for schedule in try schedules(of: id, in: context) { context.delete(schedule) }
        for thread in try threads(of: id, in: context) { (thread.agentID, thread.agentTaskID) = (nil, nil) }
        for task in try context.fetch(FetchDescriptor(predicate: #Predicate<AgentTaskRecord> { $0.agentID == id })) { context.delete(task) }
        for channel in try context.fetch(FetchDescriptor<ChannelRecord>()) where channel.setup.members[id] != nil {
            channel.setup.members[id] = nil
            if channel.leadID == id { channel.status = .paused }
        }
        WorkspaceFolders.shared.deleteBot(id)
    }

    /// AnyRouter no longer has the agent, so it has none of its parts either. The agent stays here, whole; if it is saved
    /// again it starts over as a new one. Deletes that were waiting are done.
    static func forgetServer(of record: AgentInstanceRecord, in context: ModelContext) throws {
        record.base = nil
        if !record.setup.sync { record.accountID = nil }
        record.isDirty = true
        record.isCopyDeletionPending = false
        try forgetParts(of: record, in: context)
    }

    /// AnyRouter counts each run it gets as one of today, so runs that had ended before it got its copy of the agent would use
    /// up the daily limit and stop the next slots. So would those of days without a connection or a sign-in. They stay in the
    /// history of this device. Without a date all that have ended.
    static func keepEndedRunsHere(of id: String, before date: Date = .distantFuture, in context: ModelContext) throws {
        for run in try runs(of: id, in: context) where run.status.isFinal && !run.isOnServer && (run.endedAt ?? run.startedAt) <= date {
            run.isDirty = false
        }
    }

    /// The memory and schedules of the agent go to AnyRouter again, and the runs that have something to say. A run that had
    /// ended there, or was kept here, ended before any new copy.
    static func forgetParts(of record: AgentInstanceRecord, in context: ModelContext) throws {
        (record.memorySince, record.memoryListedAt) = (0, nil)
        for item in try memory(of: record.id, in: context) where item.scope == .agent {
            if item.deletedAt != nil { context.delete(item) } else { (item.baseUpdatedAt, item.isDirty) = (nil, true) }
        }
        for run in try runs(of: record.id, in: context) where run.channelRequestID == nil {
            (run.isOnServer, run.isDirty) = (false, run.isDirty || !run.status.isFinal)
        }
        for schedule in try schedules(of: record.id, in: context) {
            if schedule.deletedAt != nil {
                context.delete(schedule)
            } else {
                (schedule.baseUpdatedAt, schedule.isDirty) = (nil, true)
            }
        }
    }
}
