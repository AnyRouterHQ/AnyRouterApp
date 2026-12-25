import Foundation
import Observation
import SwiftData

enum AgentSyncState: Equatable, Sendable {
    case signedOut
    /// `last` is the last exchange that finished, nil before the first one.
    case idle(last: Date?)
    case syncing
    /// The key still answers, and the session that a sync needs has ended or was refused.
    case needsSignIn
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
    /// Agents with a run in their own chat that waits for the user's answer. A task asks on its own page.
    private(set) var waitingAgentIDs: Set<String> = []
    private var exchange = AgentSyncState.idle(last: nil)
    /// The id of the signed-in account, nil until a session told it. Kept for the next launch, so what belongs to which
    /// account is known offline too.
    private var knownAccountID: String?
    /// Read by every query and raised by every change, so a view that reads through the store follows it.
    private var revision = 0

    @ObservationIgnored var isSignedIn: @MainActor () -> Bool = { false }
    /// Starts a run for "Run now". Nil where nothing can run: previews and demo data.
    @ObservationIgnored var startRun: (@MainActor (String) async throws -> Void)?
    /// Starts and goes on with tasks. Nil where nothing can run.
    @ObservationIgnored weak var taskRunner: AgentRunner?
    /// The time that the notes for a bot are written at.
    @ObservationIgnored var clock: @MainActor () -> Date = { Date() }
    /// Told after every change, so notifications and wake-ups follow the schedules and runs.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// The user made a schedule or switched one on here: the moment to ask for notifications.
    @ObservationIgnored var onScheduleTurnedOn: (@MainActor () -> Void)?
    @ObservationIgnored private(set) var context: ModelContext?
    let client: AgentInstancesClient?
    let tokens: (any TokenStoring)?
    @ObservationIgnored let hints: UserDefaults?
    /// Counts sign-ins and sign-outs, so a sync that began under another account knows that it is over.
    @ObservationIgnored private var sessionCount = 0
    /// No automatic sync before this moment. An older server that refuses is not asked again and again.
    @ObservationIgnored private var nextAutomaticSync = Date.distantPast
    /// When a sync that made too many changes in a minute may go on. AnyRouter counts for each user.
    @ObservationIgnored private var continuesAt: Date?
    /// Runs that are being cut short, by id, until their replies have ended.
    @ObservationIgnored var cuts: [String: AgentRunCut] = [:]

    static let accountHintKey = "agents.accountID"

    /// Without a client nothing leaves the device (previews and demo data).
    init(
        client: AgentInstancesClient? = nil, tokens: (any TokenStoring)? = nil, hints: UserDefaults? = nil,
        context: ModelContext? = nil
    ) {
        self.client = client
        self.tokens = tokens
        self.hints = hints
        self.context = context
        knownAccountID = hints?.string(forKey: Self.accountHintKey)
        keepUnownedAgentsLocal()
        refresh()
    }

    func attach(_ context: ModelContext) {
        self.context = context
        keepUnownedAgentsLocal()
        settleRuns()
        interruptRequests()
        refresh()
    }

    // MARK: - Account

    /// Whose the agents and shared items made now are: nil while signed out, `AgentOwner.unclaimed` while the id of the
    /// signed-in account is not known yet.
    var owner: String? { isSignedIn() ? knownAccountID ?? AgentOwner.unclaimed : nil }

    /// The agent is saved to an account that is not the signed-in one. It stays on this device as it is: nothing of it is
    /// read, sent or deleted on AnyRouter until its own account signs in again.
    func belongsToAnotherAccount(_ id: String) -> Bool {
        accountBlock(id) == .otherAccount
    }

    /// Why the agent may not work here now, nil when it may. One that is saved to an account works only while that account
    /// is surely the signed-in one, so it never spends the credit of another. Signed out no account is used, and a model of
    /// this device may run.
    func accountBlock(_ id: String) -> AgentStoreError? {
        guard let saved = agent(id)?.accountID, let owner, saved != owner else { return nil }
        return owner == AgentOwner.unclaimed ? .accountUnknown : .otherAccount
    }

    /// Called at every sign-in and sign-out. What was made for an account that never became known turns local, so it does
    /// not go to the next one.
    func accountChanged(signedIn: Bool) {
        sessionCount += 1
        stopLiveReplies()
        remember(nil)
        for record in stored(AgentInstanceRecord.self) where record.accountID == AgentOwner.unclaimed { makeLocal(record) }
        for item in stored(AgentMemoryItem.self) where item.accountID == AgentOwner.unclaimed {
            item.accountID = nil
            // Its agent keeps it. Shared with all agents it could reach the next account.
            if item.agentID == nil { context?.delete(item) } else { item.scopeRaw = AgentMemoryScope.agent.rawValue }
        }
        exchange = exchange == .syncing ? .syncing : .idle(last: nil)
        (nextAutomaticSync, continuesAt) = (.distantPast, nil)
        // A cloud model may have been missing for want of a sign-in, so the slots that wait are looked at again at once.
        for schedule in stored(AgentScheduleRecord.self) { schedule.heldSlot = nil }
        try? context?.save()
        refresh()
        if signedIn { Task { await sync() } }
    }

    private func remember(_ account: String?) {
        knownAccountID = account
        hints?.set(account, forKey: Self.accountHintKey)
    }

    /// Gives what was made since the sign-in to the account, now that its id is known.
    private func claim(for account: String) {
        remember(account)
        for record in stored(AgentInstanceRecord.self) where record.accountID == AgentOwner.unclaimed { record.accountID = account }
        for item in stored(AgentMemoryItem.self) where item.accountID == AgentOwner.unclaimed { item.accountID = account }
    }

    /// An agent that is marked as saved and has no account (only builds that were never released wrote one) is an agent of
    /// this device.
    private func keepUnownedAgentsLocal() {
        for record in stored(AgentInstanceRecord.self) where record.accountID == nil && record.setup.sync { makeLocal(record) }
        try? context?.save()
    }

    private func makeLocal(_ record: AgentInstanceRecord) {
        if record.deletedAt != nil {
            context?.delete(record)
            return
        }
        (record.accountID, record.base, record.isCopyDeletionPending) = (nil, nil, false)
        record.setup.sync = false
        for item in items(of: record.id) where item.scope == .agent { item.isLocalOnly = true }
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
        if clean.setup.sync, owner == nil { throw AgentStoreError.signInFirst }
        return try change { context in
            let record = AgentInstanceRecord(
                id: UUID().uuidString.lowercased(), name: clean.name, createdAt: now, updatedAt: now, isDirty: true)
            clean.write(to: record)
            if clean.setup.sync { record.accountID = owner }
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
                for thread in try AgentParts.chats(of: id, in: context) { thread.modelID = Self.modelID(clean.modelRef) }
            }
            clean.write(to: record)
            // With other tools or another model it may run here now, so it is looked at again at once.
            for schedule in schedules(for: id) { schedule.heldSlot = nil }
            Self.touch(record, now)
        }
    }

    /// What it does for a channel and its tasks end. Its own chat goes on: the user is in it, or can stop its run.
    func pause(_ id: String, now: Date = Date()) throws {
        try setStatus(.paused, on: id, now: now)
        stopWorkOutsideChat(of: id)
    }

    private func stopWorkOutsideChat(of id: String) {
        for task in agentTasks(of: id) { try? stopAgentTask(task.id) }
        stopReplies(of: id, inChannels: true)
    }

    func resume(_ id: String, now: Date = Date()) throws { try setStatus(.active, on: id, now: now) }

    private func setStatus(_ status: AgentStatus, on id: String, now: Date) throws {
        let record = try owned(id)
        try change { _ in
            record.status = status
            Self.touch(record, now)
        }
    }

    /// Deletes the agent with its memory, runs and schedules, here and on AnyRouter. Its chat and those of its tasks stay as
    /// plain chats.
    func delete(_ id: String, now: Date = Date()) throws {
        let record = try owned(id)
        stopReplies(of: id)
        try change { context in
            try AgentParts.remove(of: id, in: context)
            if record.accountID == nil {
                context.delete(record)
            } else {
                record.deletedAt = now
                record.isDirty = true
                record.tidiedNotesJSON = nil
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
        if isOn, record.accountID == nil, owner == nil { throw AgentStoreError.signInFirst }
        if isOn, belongsToAnotherAccount(id) { throw AgentStoreError.otherAccount }
        let isTurnedOn = isOn && !record.setup.sync
        try change { context in
            // Also with a copy from before: what ran while saving was off would count as runs of today.
            if isTurnedOn { try AgentParts.keepEndedRunsHere(of: id, in: context) }
            record.setup.sync = isOn
            record.isCopyDeletionPending = deletingCopy && record.base != nil
            if isOn { record.accountID = record.accountID ?? owner } else if record.base == nil { record.accountID = nil }
            // A shared item that AnyRouter has belongs to all agents there, so it stays saved without this one.
            for item in try AgentParts.memory(of: id, in: context) where item.scope == .agent || item.baseUpdatedAt == nil {
                if item.scope == .user {
                    guard item.accountID == nil || item.accountID == owner else { continue }
                    if isOn { item.accountID = owner }
                }
                item.isLocalOnly = !isOn
            }
            Self.touch(record, now)
        }
    }

    /// Something about a saved agent has not reached AnyRouter. It goes with a later sync.
    func hasUnsentChanges(_ id: String) -> Bool {
        guard let record = agent(id) else { return false }
        guard record.setup.sync else { return record.isCopyDeletionPending }
        return unsent(of: record).contains { !$0.isTooLarge }
    }

    /// Something about a saved agent is too large for AnyRouter. It stays on this device only, until it is edited.
    func isTooLargeToSave(_ id: String) -> Bool {
        guard let record = agent(id), record.setup.sync else { return false }
        return unsent(of: record).contains { $0.isTooLarge }
    }

    private func unsent(of record: AgentInstanceRecord) -> [any AgentSaved] {
        let id = record.id
        var all: [any AgentSaved] = [record]
        all += items(of: id)
        all += fetch(#Predicate<AgentScheduleRecord> { $0.agentID == id }, by: SortDescriptor(\.createdAt))
        all += fetch(#Predicate<AgentInstanceRun> { $0.agentID == id }, by: SortDescriptor(\.startedAt))
        return all.filter { $0.isDirty }
    }

    /// The sync of a launch and of a return to the app: at most one in five minutes, and one in half an hour after a server
    /// that refused something. A sign-in and `sync()` do not wait.
    func syncIfDue(now: Date = Date()) async {
        guard now >= nextAutomaticSync else { return }
        await sync(now: now)
    }

    /// Goes on with a sync that made too many changes in a minute, once AnyRouter takes more. What was sent stays sent.
    func continueSync(now: Date = Date()) async {
        guard continuesAt != nil else { return }
        await sync(now: now)
    }

    /// Reads and sends what changed. It does nothing signed out or before AnyRouter takes changes again, and never throws:
    /// `syncState` says how it went.
    func sync(now: Date = Date()) async {
        guard let client, let tokens, let context, isSignedIn(), exchange != .syncing else { return }
        guard mayAsk(at: now) else { return }
        exchange = .syncing
        (nextAutomaticSync, continuesAt) = (now.addingTimeInterval(300), nil)
        let session = sessionCount
        let started = ContinuousClock.now
        do {
            let account = try await client.accountID()
            if session == sessionCount {
                claim(for: account)
                try await AgentSyncer(client: client, tokens: tokens, context: context, account: account).run(now: now)
                // Paused on another device.
                for agent in agents where agent.status == .paused { stopWorkOutsideChat(of: agent.id) }
            }
            exchange = .idle(last: now)
        } catch {
            exchange = error is AgentInstancesClient.SessionNeeded ? .needsSignIn : .failed(Self.words(for: error))
            if AgentSyncer.isRefusal(error) { nextAutomaticSync = now.addingTimeInterval(1_800) }
            if let limited = error as? AgentRateLimited, session == sessionCount {
                // The wait counts from the answer, and a long sync began minutes before it.
                leaveAlone(until: now.addingTimeInterval((ContinuousClock.now - started) / .seconds(1) + limited.wait))
            }
        }
        refresh()
        // Another account signed in meanwhile, and its own sync found this one still going.
        if session != sessionCount {
            exchange = .idle(last: nil)
            await sync(now: now)
        }
    }

    /// The fix behind the note over the list. It first tries again, because a session that could not be read once, such as at
    /// a launch without a connection, needs no sign-in. `signIn` also returns when the user closed the sheet.
    func repairSync(signIn: @MainActor () async throws -> Void) async throws {
        await sync()
        guard syncState == .needsSignIn else { return }
        try await signIn()
        await sync()
    }

    /// AnyRouter asked for time. It counts for each user, so a sync and the claim of a slot wait together.
    func leaveAlone(until date: Date) { (nextAutomaticSync, continuesAt) = (date, date) }

    func mayAsk(at now: Date) -> Bool { now >= continuesAt ?? .distantPast }

    /// A server that does not know a field or a route yet answers 400 or 404, and its words are not for a user.
    private static func words(for error: any Error) -> String {
        switch error {
        case AnyRouterError.http(status: 400, message: _), AnyRouterError.http(status: 404, message: _):
            "AnyRouter did not take some changes. They stay on this device and are sent again later."
        case is AgentRateLimited: "It takes only so many changes a minute. The rest is sent a little later."
        default: error.localizedDescription
        }
    }

    /// Stores a credential for the agent on AnyRouter. It is write-only there and is never kept on the device.
    func setCredential(_ secret: String, hint: String?, for id: String) async throws {
        let saved = try owned(id)
        guard saved.base != nil, let account = saved.accountID, let client, let tokens else { throw AgentStoreError.notSaved }
        guard isSignedIn() else { throw AgentStoreError.signInFirst }
        guard !belongsToAnotherAccount(id) else { throw AgentStoreError.otherAccount }
        // The request goes out only with a session of the agent's own account.
        try await client.acting(as: account).putAuth(id: id, secret: secret, hint: hint, tokens: tokens)
        let record = try owned(id)
        try change { _ in
            record.authConfigured = true
            record.authHint = hint
        }
    }

    // MARK: - Chat

    /// The agent's chat, made on first use. Its instructions are the agent's goal and instructions, written again each time
    /// so an edited agent speaks with its new setup. The app's own memories start off in it: what the agent does with them
    /// would be saved with its runs.
    func openThread(for id: String, now: Date = Date()) throws -> UUID {
        let record = try owned(id)
        return try change { context in
            let kept = try AgentParts.chats(of: id, in: context).filter { !$0.isArchived }.max { $0.updatedAt < $1.updatedAt }
            let thread = kept ?? ThreadRecord(title: record.name, createdAt: now, modelID: Self.modelID(record.modelRef))
            if kept == nil {
                thread.titleSource = .user
                thread.agentID = id
                thread.memoryOff = true
                context.insert(thread)
            }
            thread.instructions = AgentPromptLogic.instructions(name: record.name, setup: record.setup)
            return thread.id
        }
    }

    // MARK: - Memory

    /// What the agent remembers and what all agents share, latest change first. This is also what a prompt may use: a shared
    /// item of another account is not in it.
    func memory(for id: String) -> [AgentMemoryItem] {
        visible(to: id)
    }

    /// No agent sees only the shared items.
    private func visible(to id: String?) -> [AgentMemoryItem] {
        fetch(#Predicate<AgentMemoryItem> { $0.deletedAt == nil }, by: SortDescriptor(\.updatedAt, order: .reverse))
            .filter { $0.scope == .user ? $0.accountID == nil || $0.accountID == owner : $0.agentID == id }
    }

    @discardableResult
    func addMemory(
        _ text: String, kind: String = "fact", scope: AgentMemoryScope = .agent, source: AgentMemorySource = .user,
        readOutside: Bool? = nil, for id: String, now: Date = Date()
    ) throws -> AgentMemoryItem {
        let record = try owned(id)
        let known = memory(for: id)
        let clean = try Self.memoryText(text, besides: known)
        guard known.count(where: { $0.scope == scope }) < AgentLimits.memoryItems else { throw AgentStoreError.memoryFull }
        return try change { context in
            let item = AgentMemoryItem(
                agentID: id, scope: scope, kind: kind, text: clean, source: source, accountID: scope == .user ? owner : nil,
                isLocalOnly: !record.setup.sync, readOutside: readOutside, now: now)
            context.insert(item)
            return item
        }
    }

    /// An item the user edits becomes the user's own, so tidying never changes it. It keeps its mark: the rest of the text may
    /// still be what the agent read somewhere.
    func editMemory(
        _ item: AgentMemoryItem, text: String, source: AgentMemorySource = .user, readOutside: Bool? = nil, now: Date = Date()
    ) throws {
        let clean = try Self.memoryText(text, besides: visible(to: item.agentID).filter { $0.id != item.id })
        let mark = readOutside ?? item.mayHoldOutsideText
        try change { try rewrite(item, text: clean, source: source, readOutside: mark, in: $0, now: now) }
    }

    func rewrite(
        _ item: AgentMemoryItem, text: String, source: AgentMemorySource, readOutside: Bool, in context: ModelContext, now: Date
    ) throws {
        try AgentParts.dropFromPrompts(item.text, in: context)
        forgetTidied(item, withRemoved: false)
        item.text = text
        item.sourceRaw = source.rawValue
        item.readOutside = readOutside
        item.updatedAt = now
        item.isDirty = true
    }

    /// The text is erased at once. What AnyRouter may have stays as an empty marker until the delete is sent.
    func deleteMemory(_ item: AgentMemoryItem, now: Date = Date()) throws {
        try change { try erase(item, in: $0, now: now) }
    }

    func erase(_ item: AgentMemoryItem, in context: ModelContext, now: Date) throws {
        try AgentParts.dropFromPrompts(item.text, in: context)
        forgetTidied(item, withRemoved: true)
        if item.isLocalOnly, item.baseUpdatedAt == nil {
            context.delete(item)
        } else {
            item.text = ""
            item.deletedAt = now
            item.updatedAt = now
            item.isDirty = true
        }
    }

    /// Case and diacritics do not make a new memory.
    private static func memoryText(_ text: String, besides known: [AgentMemoryItem]) throws -> String {
        func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw AgentStoreError.memoryEmpty }
        guard clean.utf16.count <= AgentLimits.memoryLength else { throw AgentStoreError.tooLong(limit: AgentLimits.memoryLength) }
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

    /// `scheduleID` is set only for a follow-up of the bot (`AgentFollowUpLogic`).
    @discardableResult
    func addSchedule(
        _ draft: AgentScheduleDraft, for id: String, id scheduleID: String = UUID().uuidString.lowercased(), now: Date = Date()
    ) throws -> AgentScheduleRecord {
        _ = try owned(id)
        let prompt = try Self.prompt(of: draft)
        guard draft.rule.isValid(now: now) else { throw AgentStoreError.scheduleInvalid }
        try pruneFollowUps(of: id, now: now)
        guard schedules(for: id).count < AgentLimits.schedules else { throw AgentStoreError.schedulesFull }
        let added = try change { context in
            let record = AgentScheduleRecord(
                id: scheduleID, agentID: id, title: draft.title, prompt: prompt, rule: draft.rule, timeZoneID: draft.timeZoneID,
                isEnabled: draft.isEnabled, now: now)
            context.insert(record)
            return record
        }
        if draft.isEnabled { onScheduleTurnedOn?() }
        return added
    }

    /// A new time, or switching the schedule on, starts from now: it does not run for a slot that passed before the change.
    /// So a single run whose time has passed cannot be switched on.
    func updateSchedule(_ record: AgentScheduleRecord, with draft: AgentScheduleDraft, now: Date = Date()) throws {
        let prompt = try Self.prompt(of: draft)
        let isNewTime = draft.rule != record.rule || draft.timeZoneID != record.timeZoneID
        guard !isNewTime || draft.rule.isValid(now: now) else { throw AgentStoreError.scheduleInvalid }
        let isTurnedOn = draft.isEnabled && !record.isEnabled
        if isTurnedOn, record.hasPassed(at: now), !isNewTime { throw AgentStoreError.timePassed }
        try change { _ in
            if isNewTime || isTurnedOn { record.activeFrom = now }
            if isNewTime { record.rule = draft.rule }
            record.title = draft.title
            record.prompt = prompt
            record.timeZoneID = draft.timeZoneID
            record.isEnabled = draft.isEnabled
            record.updatedAt = now
            record.isDirty = true
        }
        if isTurnedOn { onScheduleTurnedOn?() }
    }

    func deleteSchedule(_ record: AgentScheduleRecord, now: Date = Date()) throws {
        let isLocal = agent(record.agentID)?.accountID == nil
        try change { context in
            if record.baseUpdatedAt == nil, isLocal {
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
        for (text, limit) in [(draft.title, AgentLimits.scheduleTitleLength), (prompt, AgentLimits.schedulePromptLength)]
        where text.utf16.count > limit { throw AgentStoreError.tooLong(limit: limit) }
        return prompt
    }

    // MARK: - Helpers

    private static func modelID(_ ref: String?) -> String { ref ?? AppleFoundationEngine.modelID }

    private static func touch(_ record: AgentInstanceRecord, _ now: Date) {
        record.updatedAt = now
        record.isDirty = true
    }

    func owned(_ id: String) throws -> AgentInstanceRecord {
        guard context != nil else { throw AgentStoreError.notReady }
        guard let record = agent(id) else { throw AgentStoreError.notFound }
        return record
    }

    func change<T>(_ work: (ModelContext) throws -> T) throws -> T {
        guard let context else { throw AgentStoreError.notReady }
        let result = try work(context)
        try context.save()
        refresh()
        return result
    }

    func refresh() {
        revision += 1
        badges = agents.reduce(into: [:]) { $0[$1.id] = AgentBadge(name: $1.name, icon: $1.icon) }
        let waiting = AgentInstanceRunStatus.waitingApproval.rawValue
        let runs = fetch(#Predicate<AgentInstanceRun> { $0.statusRaw == waiting }, by: SortDescriptor(\.startedAt))
        waitingAgentIDs = Set(runs.filter { $0.channelRequestID == nil && $0.agentTaskID == nil }.map(\.agentID))
        onChange?()
    }

    private func items(of id: String) -> [AgentMemoryItem] {
        let agent: String? = id
        return fetch(#Predicate<AgentMemoryItem> { $0.agentID == agent }, by: SortDescriptor(\.createdAt))
    }

    func stored<T: PersistentModel>(_ type: T.Type) -> [T] {
        (try? context?.fetch(FetchDescriptor<T>())) ?? []
    }

    /// Empty before a context is attached.
    func fetch<T: PersistentModel>(_ predicate: Predicate<T>, by sort: SortDescriptor<T>) -> [T] {
        _ = revision
        return (try? context?.fetch(FetchDescriptor(predicate: predicate, sortBy: [sort]))) ?? []
    }
}

extension AgentScheduleRecord {
    /// A single run whose time is over: it cannot run any more.
    func hasPassed(at now: Date) -> Bool {
        if case .once(let date) = rule { return date <= now }
        return false
    }
}
