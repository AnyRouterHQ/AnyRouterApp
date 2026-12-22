import Foundation
import SwiftData

/// Channels, their chats and what the user asked in them.
extension AgentStore {
    /// Newest first.
    var channels: [ChannelRecord] {
        fetch(#Predicate<ChannelRecord> { _ in true }, by: SortDescriptor(\.createdAt, order: .reverse))
    }

    func channel(_ id: String) -> ChannelRecord? {
        fetch(#Predicate<ChannelRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    @discardableResult
    func createChannel(_ draft: ChannelDraft, now: Date = Date()) throws -> ChannelRecord {
        let (clean, leadID) = try draft.validated(bots: Set(agents.map(\.id)))
        return try change { context in
            let channel = ChannelRecord(name: clean.name, topic: clean.topic, leadID: leadID, now: now)
            channel.setup = ChannelConfig(members: clean.members.mapValues { Self.joining($0, now) }, moneyLimitUSD: clean.moneyLimitUSD)
            context.insert(channel)
            return channel
        }
    }

    /// A bot that is new, or that may use its cloud model from now on, sees only what is written after this.
    func updateChannel(_ id: String, with draft: ChannelDraft, now: Date = Date()) throws {
        let channel = try ownedChannel(id)
        let (clean, leadID) = try draft.validated(bots: Set(agents.map(\.id)))
        try change { _ in
            var setup = channel.setup
            let known = setup.members
            setup.members = clean.members.reduce(into: [:]) { members, entry in
                let before = known[entry.key]
                let isNew = before == nil || entry.value.allowsCloud && before?.allowsCloud == false
                members[entry.key] = isNew ? Self.joining(entry.value, now) : entry.value
            }
            setup.moneyLimitUSD = clean.moneyLimitUSD
            channel.setup = setup
            (channel.name, channel.topic, channel.leadID, channel.updatedAt) = (clean.name, clean.topic, leadID, now)
        }
        stopTasksWithoutPermission(in: channel, now)
    }

    /// A bot that was taken out, or that may not use its cloud model here any more, ends what it is at.
    private func stopTasksWithoutPermission(in channel: ChannelRecord, _ now: Date) {
        let members = channel.setup.members
        for task in requests(in: channel.id).flatMap({ tasks(of: $0.id) }) where [.running, .waitingApproval].contains(task.state) {
            let isCloud = task.modelRef.flatMap(AgentRunnerLogic.source) == .anyrouter
            if let member = members[task.ownerID], member.allowsCloud || !isCloud { continue }
            if let runID = task.runID { try? stopRun(runID, now: now) }
        }
    }

    private static func joining(_ member: ChannelMember, _ now: Date) -> ChannelMember {
        var joined = member
        joined.since = now
        return joined
    }

    /// Only while its lead is there.
    func resumeChannel(_ id: String, now: Date = Date()) throws {
        let channel = try ownedChannel(id)
        guard channel.setup.members[channel.leadID] != nil else { throw ChannelStoreError.leadMissing }
        try change { _ in (channel.status, channel.updatedAt) = (.active, now) }
    }

    func pauseChannel(_ id: String, now: Date = Date()) throws {
        let channel = try ownedChannel(id)
        try change { _ in (channel.status, channel.updatedAt) = (.paused, now) }
    }

    /// Its bots stay, and so do the runs in their histories.
    func deleteChannel(_ id: String) throws {
        let channel = try ownedChannel(id)
        let requests = self.requests(in: id)
        let tasks = requests.flatMap { self.tasks(of: $0.id) }
        try change { context in
            for thread in chats(ofTasks: Set(tasks.map(\.id))) { ThreadActions.delete(thread, in: context) }
            if let thread = channelThread(id) { ThreadActions.delete(thread, in: context) }
            for task in tasks { context.delete(task) }
            for request in requests { context.delete(request) }
            for note in fetch(#Predicate<ChannelNoteRecord> { $0.channelID == id }, by: SortDescriptor(\.createdAt)) {
                context.delete(note)
            }
            context.delete(channel)
        }
        settleRuns()
    }

    func ownedChannel(_ id: String) throws -> ChannelRecord {
        guard context != nil else { throw AgentStoreError.notReady }
        guard let channel = self.channel(id) else { throw ChannelStoreError.notFound }
        return channel
    }

    // MARK: - Chats

    /// The channel's chat, made on first use.
    func openChannelThread(for id: String, now: Date = Date()) throws -> ThreadRecord {
        let channel = try ownedChannel(id)
        if let thread = channelThread(id) { return thread }
        return try change { context in
            let thread = ThreadRecord(title: channel.name, createdAt: now)
            thread.titleSource = .user
            (thread.channelID, thread.memoryOff) = (id, true)
            context.insert(thread)
            return thread
        }
    }

    func channelThread(_ id: String) -> ThreadRecord? {
        let owner: String? = id
        return fetch(#Predicate<ThreadRecord> { $0.channelID == owner }, by: SortDescriptor(\.createdAt)).first
    }

    /// The chat that a task is done in, nil before it started and once it was cleared away.
    func chat(ofTask id: String) -> ThreadRecord? {
        let task: String? = id
        return fetch(#Predicate<ThreadRecord> { $0.taskID == task }, by: SortDescriptor(\.createdAt, order: .reverse)).first
    }

    func chats(ofTasks ids: Set<String>) -> [ThreadRecord] {
        fetch(#Predicate<ThreadRecord> { $0.taskID != nil }, by: SortDescriptor(\.createdAt))
            .filter { thread in thread.taskID.map(ids.contains) == true }
    }

    // MARK: - Requests

    /// Oldest first.
    func requests(in channelID: String) -> [ChannelRequestRecord] {
        fetch(#Predicate<ChannelRequestRecord> { $0.channelID == channelID }, by: SortDescriptor(\.createdAt))
    }

    func request(_ id: String) -> ChannelRequestRecord? {
        fetch(#Predicate<ChannelRequestRecord> { $0.id == id }, by: SortDescriptor(\.createdAt)).first
    }

    /// In the order of the plan.
    func tasks(of requestID: String) -> [ChannelTaskRecord] {
        fetch(#Predicate<ChannelTaskRecord> { $0.requestID == requestID }, by: SortDescriptor(\.position))
    }

    func task(_ id: String) -> ChannelTaskRecord? {
        fetch(#Predicate<ChannelTaskRecord> { $0.id == id }, by: SortDescriptor(\.position)).first
    }

    /// Writes the user's message into the channel and queues the work for it. `origin` is that of the message
    /// (`MessageRecord.origin`).
    func addRequest(
        _ text: String, in channelID: String, to addressee: String? = nil, origin: String? = nil, now: Date = Date()
    ) throws -> ChannelRequestRecord {
        let channel = try ownedChannel(channelID)
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ChannelStoreError.messageEmpty }
        guard channel.status == .active else { throw ChannelStoreError.paused }
        let setup = channel.setup
        if let addressee, setup.members[addressee] == nil { throw ChannelStoreError.notMember }
        let dayAgo = now.addingTimeInterval(-86_400)
        guard requests(in: channelID).count(where: { $0.createdAt > dayAgo }) < setup.requestsPerDay else {
            throw ChannelStoreError.dailyLimit(setup.requestsPerDay)
        }
        let thread = try openChannelThread(for: channelID, now: now)
        return try change { context in
            let question = MessageRecord(role: .user, content: clean, createdAt: now)
            context.insert(question)
            question.thread = thread
            (question.addresseeID, question.origin) = (addressee, origin)
            thread.updatedAt = now
            let request = ChannelRequestRecord(channelID: channelID, questionID: question.id, addresseeID: addressee, now: now)
            context.insert(request)
            return request
        }
    }

    /// What the member may read of the channel besides `question`, oldest first. An answer to an earlier message can be younger
    /// than the question, which waited for it.
    func messages(besides question: MessageRecord, for member: ChannelMember) -> [MessageRecord] {
        (question.thread?.messages ?? []).filter { message in
            guard message.role == .assistant || message.createdAt < question.createdAt else { return false }
            return member.canSeeEarlier || message.createdAt >= member.since
        }.sorted { $0.createdAt < $1.createdAt }
    }
}
