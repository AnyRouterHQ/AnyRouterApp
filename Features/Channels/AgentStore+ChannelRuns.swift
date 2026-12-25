import Foundation
import SwiftData

/// What a step of a channel used.
struct ChannelUsage: Equatable, Sendable {
    var input = 0
    var output = 0
    var costUSD = 0.0
    var isCloud = false
    /// Work, without the time that a card waited for the user.
    var seconds = 0.0
}

extension ChannelUsage {
    init(_ metadata: ResponseMetadata?, modelID: String?, seconds: Double) {
        self.init(
            input: metadata?.promptTokens ?? 0, output: metadata?.completionTokens ?? 0,
            costUSD: metadata?.costUSD.map { NSDecimalNumber(decimal: $0).doubleValue } ?? 0,
            isCloud: modelID.flatMap(AgentRunnerLogic.source) == .anyrouter, seconds: max(0, seconds))
    }
}

/// The records of a request while it is worked on. `ChannelRunner` does the work.
extension AgentStore {
    func botName(_ id: String) -> String { agent(id)?.name ?? String(localized: "Deleted bot") }

    /// The request that goes on now: the one that has begun, or else the one that has waited longest.
    func nextRequest(in channelID: String) -> ChannelRequestRecord? {
        guard channel(channelID)?.status == .active else { return nil }
        let open = requests(in: channelID).filter { !$0.status.isFinal && $0.status != .interrupted }
        return open.first { $0.status != .queued } ?? open.first
    }

    /// Messages of a channel as a prompt quotes them.
    func lines(_ messages: [MessageRecord]) -> [ChannelPromptLogic.Line] {
        messages.map { message in
            let author: String? = message.role == .user ? nil : message.authorID.map(botName) ?? String(localized: "Several bots")
            return ChannelPromptLogic.Line(author: author, text: message.content)
        }
    }

    func results(of requestID: String) -> [ChannelPromptLogic.Line] {
        tasks(of: requestID).filter { !$0.isAnswer && !$0.result.isEmpty }
            .map { ChannelPromptLogic.Line(author: botName($0.ownerID), text: $0.result) }
    }

    /// An earlier answer that may repeat a page is in front of what comes later, and so is a message whose words are not the
    /// user's.
    private func readsOutsideText(_ request: ChannelRequestRecord) -> Bool {
        requests(in: request.channelID).contains { $0.id != request.id && $0.answerID != nil && $0.readOutside }
            || channelThread(request.channelID)?.messages.contains { $0.role == .user && OutsideText.isRead(by: $0) } == true
    }

    // MARK: - Steps

    func startRequest(_ request: ChannelRequestRecord) {
        try? change { _ in request.status = request.hasPlan ? .working : .planning }
    }

    func noteAway(_ away: [String: ChannelAbsence], in request: ChannelRequestRecord) {
        guard !away.isEmpty else { return }
        try? change { _ in request.away.merge(away) { $1 } }
    }

    /// The plan and the answer of the lead are one run.
    func beginLeadRun(_ run: AgentInstanceRun, for request: ChannelRequestRecord) {
        try? change { context in
            context.insert(run)
            request.leadRunID = run.id
        }
    }

    /// `parts` nil: no plan could be made, so every bot but the lead gets the message as it is. `members` are the ones that the
    /// lead was shown, itself first.
    func savePlan(
        _ parts: [ChannelPlanLogic.Part]?, of request: ChannelRequestRecord, among members: [(id: String, modelID: String)]
    ) {
        guard let lead = members.first else { return }
        var given: [(member: (id: String, modelID: String), askedBy: String?, instruction: String)] = []
        if let parts {
            given = parts.map { (members[$0.member], lead.id, $0.instruction) }
        } else {
            given = members.dropFirst().map { ($0, nil, "") }
        }
        let readOutside = readsOutsideText(request)
        try? change { context in
            for (position, part) in given.enumerated() {
                context.insert(ChannelTaskRecord(
                    requestID: request.id, kind: .part, position: position, ownerID: part.member.id, askedByID: part.askedBy,
                    instruction: part.instruction, modelRef: part.member.modelID, readOutside: readOutside))
            }
            (request.hasPlan, request.status) = (true, .working)
            if request.leadRunID != nil { request.steps += 1 }
        }
    }

    /// The task that writes the answer, made when its time comes.
    func answerTask(for request: ChannelRequestRecord, lead: String) -> ChannelTaskRecord? {
        let tasks = self.tasks(of: request.id)
        if let known = tasks.first(where: \.isAnswer) {
            try? change { _ in request.status = .answering }
            return known
        }
        let readOutside = readsOutsideText(request) || tasks.contains { !$0.result.isEmpty && $0.readOutside }
        return try? change { context in
            let task = ChannelTaskRecord(
                requestID: request.id, kind: .answer, position: tasks.count, ownerID: request.addresseeID ?? lead,
                readOutside: readOutside)
            context.insert(task)
            request.status = .answering
            return task
        }
    }

    /// The chat for a task. One that was left half done starts over.
    func makeWorkChat(
        for task: ChannelTaskRecord, in channel: ChannelRecord, model: ModelDescriptor, now: Date
    ) throws -> ThreadRecord {
        let owner = try owned(task.ownerID)
        let old = chat(ofTask: task.id)
        let joinsResults = task.isAnswer && !results(of: task.requestID).isEmpty
        return try change { context in
            if let old { ThreadActions.delete(old, in: context) }
            let thread = ThreadRecord(
                title: task.instruction.isEmpty ? channel.name : ThreadListLogic.title(fromFirstMessage: task.instruction),
                createdAt: now, modelID: model.id)
            thread.titleSource = .user
            (thread.agentID, thread.taskID, thread.memoryOff) = (owner.id, task.id, true)
            thread.toolsDisabled = joinsResults
            thread.instructions = RunBudgetLogic.clip(
                AgentPromptLogic.instructions(name: owner.name, setup: owner.setup, talks: false), tokens: ChannelRoom.forModel(model).instructions)
            context.insert(thread)
            task.usesOwnMemory = channel.setup.members[task.ownerID]?.usesOwnMemory == true
            return thread
        }
    }

    func taskStarted(_ task: ChannelTaskRecord, _ run: AgentInstanceRun, for request: ChannelRequestRecord) {
        try? change { _ in
            (task.state, task.runID, task.modelRef) = (.running, run.id, run.modelRef)
            guard task.isAnswer else { return }
            // Another bot may lead since the plan.
            if request.leadRunID != run.id { closeLeadRun(of: request, run.startedAt) }
            request.leadRunID = run.id
        }
    }

    /// A card is up, or was answered. `isNew` is false for a card that a relaunch brought back.
    func taskWaits(_ task: ChannelTaskRecord, for request: ChannelRequestRecord, isNew: Bool) {
        try? change { _ in
            (task.state, request.status) = (.waitingApproval, .waitingApproval)
            if isNew { request.cards += 1 }
        }
    }

    func taskGoesOn(_ task: ChannelTaskRecord, for request: ChannelRequestRecord) {
        guard task.state == .waitingApproval, request.status == .waitingApproval else { return }
        try? change { _ in (task.state, request.status) = (.running, task.isAnswer ? .answering : .working) }
    }

    func skipTask(_ task: ChannelTaskRecord, _ absence: ChannelAbsence, in request: ChannelRequestRecord) {
        try? change { _ in
            task.state = .skipped
            request.away[task.ownerID] = absence
        }
    }

    /// It could not start, or could not take up where it waited.
    func failTask(_ task: ChannelTaskRecord, in request: ChannelRequestRecord) {
        try? change { _ in
            task.state = .failed
            request.status = task.isAnswer ? .answering : .working
        }
    }

    /// Reads from the run and its reply how the task went. A request that was stopped meanwhile keeps its state.
    /// `wasCut`: iOS took the time away. The task starts over, by itself for a model of this device.
    func taskEnded(_ taskID: String, wasCut: Bool, seconds: Double) {
        guard let task = self.task(taskID), let request = self.request(task.requestID) else { return }
        let run = task.runID.flatMap(self.run)
        let reply = run?.messageID.flatMap(message)
        let usage = ChannelUsage(reply?.metadata, modelID: run?.modelRef, seconds: seconds)
        try? change { _ in
            Self.count(usage, in: request)
            guard !task.state.isFinal, !request.status.isFinal else { return }
            if let thread = chat(ofTask: taskID) { task.readOutside = OutsideText.isRead(in: thread) }
            // At the limit of its rounds it still answers with what it has.
            let isUsable = run?.status == .done || run?.failure == .toolRoundLimit
            // Other bots read it, so a card goes on as its words.
            let text = isUsable ? (reply?.plainContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if text.isEmpty, wasCut {
                task.state = .planned
                cutOff(request, isCloud: usage.isCloud)
                return
            }
            task.result = text
            task.state = !text.isEmpty ? .done : run?.status == .cancelled ? .cancelled : .failed
            request.status = task.isAnswer ? .answering : .working
            request.steps += 1
        }
    }

    func planEnded(_ request: ChannelRequestRecord, _ usage: ChannelUsage) {
        try? change { _ in
            Self.count(usage, in: request)
            if let run = request.leadRunID.flatMap(self.run) {
                run.inputTokens += usage.input
                run.outputTokens += usage.output
                if usage.costUSD > 0 { run.costUSD = (run.costUSD ?? 0) + usage.costUSD }
            }
        }
    }

    func planCut(_ request: ChannelRequestRecord, isCloud: Bool, now: Date) {
        guard !request.status.isFinal else { return }
        try? change { _ in
            closeLeadRun(of: request, now)
            cutOff(request, isCloud: isCloud)
        }
    }

    /// Work with a cloud model that did not end may have been paid for, so it starts again only when the user says so.
    private func cutOff(_ request: ChannelRequestRecord, isCloud: Bool) {
        request.leadRunID = nil
        if isCloud {
            request.status = .interrupted
        } else if request.status == .waitingApproval {
            request.status = .working
        }
    }

    private static func count(_ usage: ChannelUsage, in request: ChannelRequestRecord) {
        request.inputTokens += usage.input
        request.outputTokens += usage.output
        if usage.isCloud { request.cloudTokens += usage.input + usage.output }
        request.costUSD += usage.costUSD
        request.workedSeconds += usage.seconds
    }

    /// The plan is a run without a reply, which nothing else ends.
    private func closeLeadRun(of request: ChannelRequestRecord, _ now: Date) {
        guard let run = request.leadRunID.flatMap(self.run), !run.status.isFinal, run.messageID == nil else { return }
        (run.status, run.endedAt, run.updatedAt) = (.cancelled, now, now)
    }

    // MARK: - End

    /// Writes the answer into the channel. Without one the results stand below each other under the names of the bots.
    func finishRequest(_ request: ChannelRequestRecord, _ failure: ChannelFailure?, now: Date) {
        let tasks = self.tasks(of: request.id)
        let answer = tasks.first { $0.isAnswer && $0.state == .done }
        let text = answer?.result ?? ChannelPromptLogic.results(results(of: request.id))
        let thread = channelThread(request.channelID)
        let work = answer?.runID.flatMap(run)?.messageID.flatMap(message)
        try? change { context in
            if !text.isEmpty, let thread {
                let message = MessageRecord(
                    role: .assistant, content: text, createdAt: now, modelName: work?.modelName, modelID: work?.modelID)
                context.insert(message)
                message.thread = thread
                message.authorID = answer?.ownerID
                message.metadata = work?.metadata
                thread.updatedAt = now
                request.answerID = message.id
            }
            request.readOutside = answer?.readOutside ?? tasks.contains { !$0.result.isEmpty && $0.readOutside }
            for task in tasks where !task.state.isFinal { task.state = .cancelled }
            request.status = failure == nil ? .done : .failed
            (request.failure, request.endedAt) = (failure, now)
            closeLeadRun(of: request, now)
            let old = requests(in: request.channelID).dropLast(ChannelLimits.keptRequests).filter { $0.status.isFinal }
            for thread in chats(ofTasks: Set(old.flatMap { self.tasks(of: $0.id) }.map(\.id))) { ThreadActions.delete(thread, in: context) }
        }
    }

    /// The user's Stop, saved before anything ends, so nothing goes on also when the app is closed now. Returns the runs to end.
    func cancelRequests(in channelID: String, now: Date) -> [String] {
        let open = requests(in: channelID).filter { !$0.status.isFinal }
        return open.flatMap { cancelRequest($0, now: now) }
    }

    @discardableResult
    func cancelRequest(_ request: ChannelRequestRecord, now: Date) -> [String] {
        let tasks = self.tasks(of: request.id).filter { !$0.state.isFinal }
        try? change { _ in
            for task in tasks { task.state = .cancelled }
            (request.status, request.endedAt) = (.cancelled, now)
            closeLeadRun(of: request, now)
        }
        return tasks.compactMap(\.runID)
    }

    // MARK: - After the app was closed

    /// Finished work stays, and a card that waits comes back when the channel is opened. The rest goes on when the user says so.
    func interruptRequests(now: Date = Date()) {
        let open = stored(ChannelRequestRecord.self).filter { !$0.status.isFinal && $0.status != .interrupted }
        guard !open.isEmpty else { return }
        let waiting = waitingReplies
        try? change { _ in
            for request in open {
                let tasks = self.tasks(of: request.id)
                let asking = tasks.first { $0.state == .waitingApproval }?.runID.flatMap(run)?.messageID
                if let asking, waiting.contains(asking) { continue }
                for task in tasks where !task.state.isFinal { task.state = .planned }
                closeLeadRun(of: request, now)
                (request.status, request.leadRunID) = (.interrupted, nil)
            }
        }
    }

    /// The user's Continue: only what is missing is done.
    func resumeRequest(_ id: String) throws -> ChannelRequestRecord {
        guard let request = self.request(id) else { throw ChannelStoreError.notFound }
        guard channel(request.channelID)?.status == .active else { throw ChannelStoreError.paused }
        if request.status == .interrupted { try change { _ in request.status = .queued } }
        return request
    }
}
