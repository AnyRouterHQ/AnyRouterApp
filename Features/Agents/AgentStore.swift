import Foundation
import Observation
import SwiftData

enum AgentSyncState: Equatable, Sendable {
    case signedOut
    /// `last` is the last exchange that finished, nil before the first one.
    case idle(last: Date?)
    case syncing
    case failed(String)
}

/// What a chat row shows for the agent behind it.
struct AgentBadge: Equatable, Sendable {
    var name: String
    /// An SF Symbol name, nil for the default agent symbol.
    var icon: String?
}

/// Every read and write of agents goes through here. A write is stored on the device at once and works signed out; `sync`
/// sends it later. Views may read the records with `@Query` too, but they write through this store, which checks the limits
/// and marks what still has to be sent.
@MainActor @Observable
final class AgentStore {
    /// Name and icon by agent id, kept ready so a chat row does not ask the database.
    private(set) var badges: [String: AgentBadge] = [:]
    /// Agents with a run that waits for the user's answer.
    private(set) var waitingAgentIDs: Set<String> = []
    private var exchange = AgentSyncState.idle(last: nil)
    /// Read by every query and raised by every change, so a view that reads through the store follows it.
    private var revision = 0

    @ObservationIgnored var isSignedIn: @MainActor () -> Bool = { false }
    @ObservationIgnored private var context: ModelContext?
    private let client: AgentInstancesClient?
    private let tokens: (any TokenStoring)?

    /// Without a client nothing leaves the device (previews and demo data).
    init(client: AgentInstancesClient? = nil, tokens: (any TokenStoring)? = nil, context: ModelContext? = nil) {
        self.client = client
        self.tokens = tokens
        self.context = context
        refresh()
    }

    func attach(_ context: ModelContext) {
        self.context = context
        refresh()
    }

    // MARK: - Agents

    /// Newest first.
    var agents: [AgentInstanceRecord] {
        fetch(#Predicate<AgentInstanceRecord> { $0.deletedAt == nil }, by: SortDescriptor(\.createdAt, order: .reverse))
    }

    func agent(_ id: String) -> AgentInstanceRecord? { agents.first { $0.id == id } }

    func badge(for thread: ThreadRecord) -> AgentBadge? { thread.agentID.flatMap { badges[$0] } }

    var waitingCount: Int { waitingAgentIDs.count }

    /// A form for a new agent: Apple's model, and saved to AnyRouter when the user is signed in.
    func newDraft() -> AgentDraft { AgentDraft(sync: isSignedIn()) }

    @discardableResult
    func create(_ draft: AgentDraft, now: Date = Date()) throws -> AgentInstanceRecord {
        let clean = try draft.validated()
        return try change { context in
            let record = AgentInstanceRecord(
                id: UUID().uuidString.lowercased(), name: clean.name, createdAt: now, updatedAt: now, isDirty: true)
            clean.write(to: record)
            context.insert(record)
            return record
        }
    }

    /// Everything but the "Save to AnyRouter" switch, which `startSaving` and `stopSaving` move.
    func update(_ id: String, with draft: AgentDraft, now: Date = Date()) throws {
        let record = try owned(id)
        var clean = try draft.validated()
        clean.setup.sync = record.setup.sync
        try change { context in
            // The agent's chat follows a new model. A model picked in the chat itself stays until then.
            if clean.modelRef != record.modelRef {
                for thread in try AgentParts.threads(of: id, in: context) { thread.modelID = Self.modelID(clean.modelRef) }
            }
            clean.write(to: record)
            Self.touch(record, now)
        }
    }

    func pause(_ id: String, now: Date = Date()) throws { try setStatus(.paused, on: id, now: now) }
    func resume(_ id: String, now: Date = Date()) throws { try setStatus(.active, on: id, now: now) }

    private func setStatus(_ status: AgentStatus, on id: String, now: Date) throws {
        let record = try owned(id)
        try change { _ in
            record.status = status
            Self.touch(record, now)
        }
    }

    /// Deletes the agent with its memory, runs and schedules, here and on AnyRouter. Its chat stays as a plain chat.
    func delete(_ id: String, now: Date = Date()) throws {
        let record = try owned(id)
        try change { context in
            try AgentParts.remove(of: id, in: context)
            if record.base == nil, !record.setup.sync {
                context.delete(record)
            } else {
                record.deletedAt = now
                record.isDirty = true
            }
        }
    }

    // MARK: - Save to AnyRouter

    var syncState: AgentSyncState { isSignedIn() ? exchange : .signedOut }

    /// Whether AnyRouter has a copy, so turning saving off has to ask what happens to it.
    func hasServerCopy(_ id: String) -> Bool { agent(id)?.base != nil }

    func startSaving(_ id: String, now: Date = Date()) throws { try setSaving(true, on: id, deletingCopy: false, now: now) }

    /// Nothing about the agent is sent from now on. A copy that stays on AnyRouter is left as it is and never read back into
    /// this device's agent. With `deletingCopy` the next sync deletes it there, and other devices lose the agent.
    func stopSaving(_ id: String, deletingCopy: Bool, now: Date = Date()) throws {
        try setSaving(false, on: id, deletingCopy: deletingCopy, now: now)
    }

    private func setSaving(_ isOn: Bool, on id: String, deletingCopy: Bool, now: Date) throws {
        let record = try owned(id)
        try change { context in
            record.setup.sync = isOn
            record.isCopyDeletionPending = deletingCopy && record.base != nil
            for item in try AgentParts.memory(of: id, in: context) { item.isLocalOnly = !isOn }
            Self.touch(record, now)
        }
    }

    /// Something about a saved agent has not reached AnyRouter. It goes with a later sync.
    func hasUnsentChanges(_ id: String) -> Bool {
        guard let record = agent(id) else { return false }
        guard record.setup.sync else { return record.isCopyDeletionPending }
        let owner: String? = id
        let items = fetch(#Predicate<AgentMemoryItem> { $0.agentID == owner && $0.isDirty }, by: SortDescriptor(\.createdAt))
        let schedules = fetch(
            #Predicate<AgentScheduleRecord> { $0.agentID == id && $0.isDirty }, by: SortDescriptor(\.createdAt))
        let runs = fetch(#Predicate<AgentInstanceRun> { $0.agentID == id && $0.isDirty }, by: SortDescriptor(\.startedAt))
        return record.isDirty || !(items.isEmpty && schedules.isEmpty && runs.isEmpty)
    }

    /// Reads and sends what changed. It does nothing signed out, and never throws: `syncState` says how it went.
    func sync() async {
        guard let client, let tokens, let context, isSignedIn(), exchange != .syncing else { return }
        exchange = .syncing
        do {
            try await AgentSyncer(client: client, tokens: tokens, context: context).run()
            exchange = .idle(last: Date())
        } catch {
            exchange = .failed(error.localizedDescription)
        }
        refresh()
    }

    /// Stores a credential for the agent on AnyRouter. It is write-only there and is never kept on the device.
    func setCredential(_ secret: String, hint: String?, for id: String) async throws {
        guard try owned(id).base != nil, let client, let tokens else { throw AgentStoreError.notSaved }
        try await client.putAuth(id: id, secret: secret, hint: hint, tokens: tokens)
        let record = try owned(id)
        try change { _ in
            record.authConfigured = true
            record.authHint = hint
        }
    }

    // MARK: - Chat and runs

    /// The agent's chat, made on first use. Its instructions are the agent's goal and instructions, written again each time
    /// so an edited agent speaks with its new setup.
    func openThread(for id: String, now: Date = Date()) throws -> UUID {
        let record = try owned(id)
        return try change { context in
            let kept = try AgentParts.threads(of: id, in: context).filter { !$0.isArchived }.max { $0.updatedAt < $1.updatedAt }
            let thread = kept ?? ThreadRecord(title: record.name, createdAt: now, modelID: Self.modelID(record.modelRef))
            if kept == nil {
                thread.titleSource = .user
                thread.agentID = id
                context.insert(thread)
            }
            thread.instructions = AgentPromptLogic.instructions(name: record.name, setup: record.setup)
            return thread.id
        }
    }

    /// Newest first.
    func runs(for id: String) -> [AgentInstanceRun] {
        fetch(#Predicate<AgentInstanceRun> { $0.agentID == id }, by: SortDescriptor(\.startedAt, order: .reverse))
    }

    /// False until this version can run an agent by itself, so "Run now" shows as disabled.
    var canRunNow: Bool { false }

    /// Starts a run now. Not built yet: it always throws, and records no run.
    func runNow(_ id: String) async throws {
        guard try owned(id).status == .active else { throw AgentStoreError.paused }
        throw AgentStoreError.cannotRunYet
    }

    /// Ends a run that is going or waits for an answer. A run that already ended stays as it is.
    func stopRun(_ runID: String, now: Date = Date()) throws {
        let found = fetch(#Predicate<AgentInstanceRun> { $0.id == runID }, by: SortDescriptor(\.startedAt))
        guard let run = found.first else { throw AgentStoreError.notFound }
        guard !run.status.isFinal else { return }
        try change { _ in
            run.status = .cancelled
            run.endedAt = now
            run.updatedAt = now
            run.isDirty = true
        }
    }

    // MARK: - Memory

    /// What the agent remembers and what all agents share, latest change first.
    func memory(for id: String) -> [AgentMemoryItem] {
        visible(to: id)
    }

    /// No agent sees only the shared items.
    private func visible(to id: String?) -> [AgentMemoryItem] {
        fetch(#Predicate<AgentMemoryItem> { $0.deletedAt == nil }, by: SortDescriptor(\.updatedAt, order: .reverse))
            .filter { $0.scope == .user || $0.agentID == id }
    }

    @discardableResult
    func addMemory(
        _ text: String, kind: String = "fact", scope: AgentMemoryScope = .agent, source: AgentMemorySource = .user,
        for id: String, now: Date = Date()
    ) throws -> AgentMemoryItem {
        let record = try owned(id)
        let known = memory(for: id)
        let clean = try Self.memoryText(text, besides: known)
        guard known.count(where: { $0.scope == scope }) < AgentLimits.memoryItems else { throw AgentStoreError.memoryFull }
        return try change { context in
            let item = AgentMemoryItem(
                agentID: id, scope: scope, kind: kind, text: clean, source: source, isLocalOnly: !record.setup.sync, now: now)
            context.insert(item)
            return item
        }
    }

    /// An item the user edits becomes the user's own, so tidying never changes it.
    func editMemory(_ item: AgentMemoryItem, text: String, source: AgentMemorySource = .user, now: Date = Date()) throws {
        let clean = try Self.memoryText(text, besides: visible(to: item.agentID).filter { $0.id != item.id })
        try change { _ in
            item.text = clean
            item.sourceRaw = source.rawValue
            item.updatedAt = now
            item.isDirty = true
        }
    }

    /// The text is erased at once. What AnyRouter may have stays as an empty marker until the delete is sent.
    func deleteMemory(_ item: AgentMemoryItem, now: Date = Date()) throws {
        try change { context in
            if item.isLocalOnly, item.baseUpdatedAt == nil {
                context.delete(item)
            } else {
                item.text = ""
                item.deletedAt = now
                item.updatedAt = now
                item.isDirty = true
            }
        }
    }

    /// Case and diacritics do not make a new memory.
    private static func memoryText(_ text: String, besides known: [AgentMemoryItem]) throws -> String {
        func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw AgentStoreError.memoryEmpty }
        guard clean.count <= AgentLimits.memoryLength else { throw AgentStoreError.tooLong(limit: AgentLimits.memoryLength) }
        guard !known.contains(where: { fold($0.text) == fold(clean) }) else { throw AgentStoreError.memoryDuplicate }
        return clean
    }

    // MARK: - Schedules

    /// Oldest first.
    func schedules(for id: String) -> [AgentScheduleRecord] {
        fetch(
            #Predicate<AgentScheduleRecord> { $0.agentID == id && $0.deletedAt == nil }, by: SortDescriptor(\.createdAt))
    }

    /// The agent's next slot over all its schedules, nil while it is paused.
    func nextDue(for id: String, at now: Date = Date()) -> Date? {
        guard agent(id)?.status == .active else { return nil }
        return schedules(for: id).compactMap { $0.nextDue(at: now) }.min()
    }

    @discardableResult
    func addSchedule(_ draft: AgentScheduleDraft, for id: String, now: Date = Date()) throws -> AgentScheduleRecord {
        _ = try owned(id)
        let prompt = try Self.prompt(of: draft)
        guard draft.rule.isValid(now: now) else { throw AgentStoreError.scheduleInvalid }
        guard schedules(for: id).count < AgentLimits.schedules else { throw AgentStoreError.schedulesFull }
        return try change { context in
            let record = AgentScheduleRecord(
                agentID: id, title: draft.title, prompt: prompt, rule: draft.rule, timeZoneID: draft.timeZoneID,
                isEnabled: draft.isEnabled, now: now)
            context.insert(record)
            return record
        }
    }

    /// A new time, or switching the schedule on, starts from now: it does not run for a slot that passed before the change.
    func updateSchedule(_ record: AgentScheduleRecord, with draft: AgentScheduleDraft, now: Date = Date()) throws {
        let prompt = try Self.prompt(of: draft)
        let isNewTime = draft.rule != record.rule || draft.timeZoneID != record.timeZoneID
        guard !isNewTime || draft.rule.isValid(now: now) else { throw AgentStoreError.scheduleInvalid }
        try change { _ in
            if isNewTime || (draft.isEnabled && !record.isEnabled) { record.activeFrom = now }
            if isNewTime { record.rule = draft.rule }
            record.title = draft.title
            record.prompt = prompt
            record.timeZoneID = draft.timeZoneID
            record.isEnabled = draft.isEnabled
            record.updatedAt = now
            record.isDirty = true
        }
    }

    func deleteSchedule(_ record: AgentScheduleRecord, now: Date = Date()) throws {
        let isSaved = agent(record.agentID)?.setup.sync == true
        try change { context in
            if record.baseUpdatedAt == nil, !isSaved {
                context.delete(record)
            } else {
                record.deletedAt = now
                record.updatedAt = now
                record.isDirty = true
            }
        }
    }

    private static func prompt(of draft: AgentScheduleDraft) throws -> String {
        let prompt = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { throw AgentStoreError.promptMissing }
        return prompt
    }

    // MARK: - Private

    private static func modelID(_ ref: String?) -> String { ref ?? AppleFoundationEngine.modelID }

    private static func touch(_ record: AgentInstanceRecord, _ now: Date) {
        record.updatedAt = now
        record.isDirty = true
    }

    private func owned(_ id: String) throws -> AgentInstanceRecord {
        guard context != nil else { throw AgentStoreError.notReady }
        guard let record = agent(id) else { throw AgentStoreError.notFound }
        return record
    }

    private func change<T>(_ work: (ModelContext) throws -> T) throws -> T {
        guard let context else { throw AgentStoreError.notReady }
        let result = try work(context)
        try context.save()
        refresh()
        return result
    }

    private func refresh() {
        revision += 1
        badges = agents.reduce(into: [:]) { $0[$1.id] = AgentBadge(name: $1.name, icon: $1.icon) }
        let waiting = AgentInstanceRunStatus.waitingApproval.rawValue
        let runs = fetch(#Predicate<AgentInstanceRun> { $0.statusRaw == waiting }, by: SortDescriptor(\.startedAt))
        waitingAgentIDs = Set(runs.map(\.agentID))
    }

    /// Empty before a context is attached.
    private func fetch<T: PersistentModel>(_ predicate: Predicate<T>, by sort: SortDescriptor<T>) -> [T] {
        _ = revision
        return (try? context?.fetch(FetchDescriptor(predicate: predicate, sortBy: [sort]))) ?? []
    }
}
