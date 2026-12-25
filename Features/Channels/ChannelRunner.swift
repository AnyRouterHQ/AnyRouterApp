import Foundation
import UIKit

/// Does the work of channels while the app is open: one request of a channel after the other, one step at a time. `ChannelLogic`
/// names each step. A plan is one question to the lead; every task is a reply in a chat of its own (`ChatViewModel`), so tools,
/// limits, compaction and waiting approvals work there as in any chat.
@MainActor
final class ChannelRunner {
    /// The step that a channel is at.
    private final class Going {
        let isPlan: Bool
        let isLocal: Bool
        let cut: @MainActor () -> Void
        /// The next card was up before the app closed. It is counted already.
        var takesUp = false
        /// Cards that are up, and since when.
        var cards = 0
        var askedAt = Date.distantPast
        /// Seconds that cards waited for the user.
        var waited = 0.0
        var wasCut = false

        init(isPlan: Bool, modelID: String, cut: @escaping @MainActor () -> Void) {
            self.isPlan = isPlan
            isLocal = AgentRunnerLogic.isLocal(modelID)
            self.cut = cut
        }
    }

    private struct Ready {
        let model: ModelDescriptor
        let isOnline: Bool
    }

    private struct PlanAnswer: Sendable {
        var text = ""
        var usage: Usage?
        var metadata: ResponseMetadata?
    }

    private let runner: AgentRunner
    private let approver: any ToolApproving
    private let taskSeconds: Double
    /// One for each channel at work.
    private var loops: [String: Task<Void, Never>] = [:]
    private var going: [String: Going] = [:]
    /// Channels that stopped between two steps because the user left the app.
    private var left: Set<String> = []

    private var store: AgentStore { runner.store }

    init(runner: AgentRunner, approver: any ToolApproving, taskSeconds: Double = ChannelLimits.taskSeconds) {
        self.runner = runner
        self.approver = approver
        self.taskSeconds = taskSeconds
    }

    // MARK: - The user

    /// Writes the message into the channel and starts the work, behind what the channel is at. `origin` tells words that a
    /// model wrote from the user's own (`MessageRecord.choiceOrigin`).
    @discardableResult
    func ask(_ text: String, in channelID: String, to addressee: String? = nil, origin: String? = nil) throws -> ChannelRequestRecord {
        let request = try store.addRequest(text, in: channelID, to: addressee, origin: origin, now: runner.now())
        go(channelID)
        return request
    }

    /// Goes on with a request that was interrupted. Finished work is not done again.
    func goOn(_ requestID: String) throws {
        go(try store.resumeRequest(requestID).channelID)
    }

    /// The channel is shown, or was resumed. After a launch this brings back the card that waited; nothing else is left to go on
    /// by itself then (`AgentStore.interruptRequests`).
    func open(_ channelID: String) {
        if store.nextRequest(in: channelID) != nil { go(channelID) }
    }

    /// Ends every request of the channel. Results that are there stay.
    func stop(_ channelID: String) {
        let runs = store.cancelRequests(in: channelID, now: runner.now())
        for id in runs { try? store.stopRun(id, now: runner.now()) }
        if let step = going[channelID], step.isPlan { step.cut() }
        loops[channelID]?.cancel()
    }

    // MARK: - The app

    /// Work that waits for the user's answer can wait on. A downloaded model may not go on without the app.
    func appLeft() {
        guard !runner.isInForeground() else { return }
        for (id, step) in going where step.isLocal { cut(id) }
    }

    func appCameBack() {
        for id in left { go(id) }
    }

    func watchApp(through center: NotificationCenter = .default) {
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appLeft() }
        }
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appCameBack() }
        }
    }

    private func cut(_ channelID: String) {
        guard let step = going[channelID], step.cards == 0 else { return }
        step.wasCut = true
        step.cut()
    }

    // MARK: - Steps

    /// Returns when the channel has nothing left to do.
    func finishWork(in channelID: String) async {
        while let loop = loops[channelID] { await loop.value }
    }

    private func go(_ id: String) {
        left.remove(id)
        guard loops[id] == nil else { return }
        loops[id] = Task {
            await self.work(in: id)
            self.loops[id] = nil
            // The user left the app, or wrote again right after Stop.
            guard self.store.nextRequest(in: id) != nil else { return }
            if self.runner.isInForeground() { self.go(id) } else { self.left.insert(id) }
        }
    }

    /// Asked again before each step, so nothing new starts once the user has left or pressed Stop.
    private var mayGoOn: Bool { !Task.isCancelled && runner.isInForeground() }

    private func work(in id: String) async {
        while mayGoOn, let request = store.nextRequest(in: id), let channel = store.channel(id) {
            guard let question = store.message(request.questionID) else {
                store.cancelRequest(request, now: runner.now())
                continue
            }
            if request.status == .queued { store.startRequest(request) }
            if let lead = request.leadRunID.flatMap(store.run), lead.status == .cancelled, lead.messageID == nil {
                // The user stopped the lead on its own page, before it wrote an answer.
                store.cancelRequest(request, now: runner.now())
                continue
            }
            let tasks = store.tasks(of: request.id)
            guard let step = ChannelLogic.next(request, tasks, moneyLimitUSD: channel.setup.moneyLimitUSD) else { return }
            switch step {
            case .plan: await plan(request, question)
            case .run(let taskID): await run(taskID, of: request, question)
            case .answer:
                guard let task = store.answerTask(for: request, lead: channel.leadID) else { return }
                await run(task.id, of: request, question)
            case .finish(let failure): store.finishRequest(request, failure, now: runner.now())
            }
        }
    }

    /// The request, when it is still at work after a wait.
    private func stillOpen(_ id: String) -> ChannelRequestRecord? {
        guard let request = store.request(id), !request.status.isFinal, request.status != .interrupted else { return nil }
        return request
    }

    /// The model that the bot works with now, or why it cannot. `isCounted`: its run has begun, so the daily limit has it already.
    private func check(
        _ id: String, in channelID: String, isCounted: Bool = false, needsTools: Bool = true
    ) async -> Result<Ready, ChannelAbsence> {
        let online = await runner.isOnline()
        await runner.loadModels()
        let missing = needsTools ? await runner.waitForTools(of: id, online: online) : []
        guard let bot = store.agent(id), let member = store.channel(channelID)?.setup.members[id] else { return .failure(.deleted) }
        if store.accountBlock(id) != nil { return .failure(.otherAccount) }
        guard bot.status == .active else { return .failure(.paused) }
        if !isCounted, store.reachedLimit(of: bot, now: runner.now()) != nil { return .failure(.dailyLimit) }
        switch runner.pick(for: bot, online: online, inBackground: false) {
        case .failure(.offline): return .failure(.offline)
        case .failure(.signedOut): return .failure(.signedOut)
        case .failure(.notAllowed), .failure(.appleNotAllowed): return .failure(.cloudNotAgreed)
        case .failure(.unavailable), .failure(.needsApp): return .failure(.modelUnavailable)
        case .success(let model):
            if OfflineLogic.needsNetwork(model), !member.allowsCloud { return .failure(.cloudNotAgreed) }
            return missing.isEmpty ? .success(Ready(model: model, isOnline: online)) : .failure(.toolsUnavailable)
        }
    }

    // MARK: - Plan

    private func plan(_ request: ChannelRequestRecord, _ question: MessageRecord) async {
        let (requestID, channelID) = (request.id, request.channelID)
        guard let channel = store.channel(channelID) else { return }
        let leadID = channel.leadID
        var ready: [(id: String, model: ModelDescriptor)] = []
        var away: [String: ChannelAbsence] = [:]
        for id in channel.memberIDs {
            switch await check(id, in: channelID, needsTools: id != leadID) {
            case .success(let found): ready.append((id, found.model))
            case .failure(let reason): away[id] = reason
            }
        }
        guard mayGoOn, let request = stillOpen(requestID), let question = store.message(request.questionID) else { return }
        store.noteAway(away, in: request)
        guard let lead = ready.first, lead.id == leadID, let member = store.channel(channelID)?.setup.members[leadID] else {
            return store.finishRequest(request, .botAway, now: runner.now())
        }
        let members = ready.map { (id: $0.id, modelID: $0.model.id) }
        // Nobody is there to share the work with.
        if members.count == 1 { return store.savePlan([], of: request, among: members) }

        let run = newRun(for: request, by: lead.id, model: lead.model)
        store.beginLeadRun(run, for: request)
        let asks = planRequests(question, for: member, among: members.map(\.id), in: channelID, model: lead.model)
        let work = Task {
            await self.askForPlan(asks, of: lead.id, model: lead.model, members: members.count, for: requestID, in: channelID)
        }
        let step = Going(isPlan: true, modelID: lead.model.id) { work.cancel() }
        going[channelID] = step
        let time = AgentRunTime(whenOver: { [weak self] in self?.cut(channelID) })
        let parts = await work.value
        time.end()
        going[channelID] = nil
        guard let planned = stillOpen(requestID) else { return }
        if parts == nil, step.wasCut {
            store.planCut(planned, isCloud: AgentRunnerLogic.source(of: lead.model.id) == .anyrouter, now: runner.now())
        } else {
            store.savePlan(parts, of: planned, among: members)
        }
    }

    /// The whole question, and a short one for a model that could not answer it.
    private func planRequests(
        _ question: MessageRecord, for lead: ChannelMember, among ids: [String], in channelID: String, model: ModelDescriptor
    ) -> [ModelRequest] {
        let members = ids.compactMap { store.agent($0) }.map { ChannelPromptLogic.Member(name: $0.name, goal: $0.setup.goal) }
        let room = ChannelRoom.forModel(model)
        let earlier = ChannelPromptLogic.earlier(store.lines(store.messages(besides: question, for: lead)), room: room)
        let topic = store.channel(channelID)?.topic ?? ""
        func ask(_ topic: String, _ earlier: String?) -> ModelRequest {
            ChannelPromptLogic.plan(message: question.content, topic: topic, members: members, earlier: earlier, room: room)
        }
        return [ask(topic, earlier), ask("", nil)]
    }

    private func askForPlan(
        _ asks: [ModelRequest], of leadID: String, model: ModelDescriptor, members: Int, for requestID: String, in channelID: String
    ) async -> [ChannelPlanLogic.Part]? {
        let chat = runner.registry.model(for: model)
        for (index, ask) in asks.enumerated() {
            if index > 0, await !mayAskAgain(leadID, model, for: requestID, in: channelID) { break }
            if Task.isCancelled { break }
            let started = runner.now()
            let answer = try? await withDeadline(120) { try await Self.read(chat.stream(ask)) }
            let metadata = ChatViewModel.finalMetadata(
                answer?.metadata, tokens: answer?.usage, model: model, ttftMs: nil, totalMs: 0, nameOf: { _ in nil })
            let seconds = runner.now().timeIntervalSince(started)
            if let request = store.request(requestID) {
                store.planEnded(request, ChannelUsage(metadata, modelID: model.id, seconds: seconds))
            }
            if let answer, let parts = ChannelPlanLogic.parts(in: ReasoningSplitter.answer(answer.text), members: members) { return parts }
        }
        return nil
    }

    /// The first answer can take minutes. The channel can be deleted or paused meanwhile, the lead stopped, or another account
    /// signed in.
    private func mayAskAgain(_ leadID: String, _ model: ModelDescriptor, for requestID: String, in channelID: String) async -> Bool {
        guard case .success(let ready) = await check(leadID, in: channelID, isCounted: true, needsTools: false) else { return false }
        guard let request = stillOpen(requestID), let run = request.leadRunID.flatMap(store.run), let channel = store.channel(channelID)
        else { return false }
        let hasMoney = request.costUSD == 0 || request.costUSD < channel.setup.moneyLimitUSD
        return ready.model.id == model.id && !run.status.isFinal && channel.status == .active && hasMoney
    }

    nonisolated private static func read(_ stream: AsyncThrowingStream<ModelPart, Error>) async throws -> PlanAnswer {
        var answer = PlanAnswer()
        for try await part in stream {
            switch part {
            case .text(let piece): answer.text += piece
            case .usage(let usage): answer.usage = usage
            case .metadata(let metadata): answer.metadata = metadata
            case .reasoning, .finish, .toolCall, .toolResult, .wrote: break
            }
        }
        try Task.checkCancellation()
        return answer
    }

    // MARK: - Tasks

    private func newRun(for request: ChannelRequestRecord, by id: String, model: ModelDescriptor) -> AgentInstanceRun {
        let run = AgentInstanceRun(agentID: id, trigger: .message, modelRef: model.id, now: runner.now())
        (run.channelRequestID, run.isDirty) = (request.id, false)
        runner.sign(run)
        return run
    }

    /// The plan and the answer of the lead are one run. Nil when another bot leads since the plan.
    private func leadRun(of request: ChannelRequestRecord, by id: String) -> AgentInstanceRun? {
        guard let run = request.leadRunID.flatMap(store.run), run.agentID == id else { return nil }
        return run
    }

    private func run(_ taskID: String, of request: ChannelRequestRecord, _ question: MessageRecord) async {
        guard let next = store.task(taskID) else { return }
        let (requestID, channelID, ownerID) = (request.id, request.channelID, next.ownerID)
        if next.state == .waitingApproval { return await takeUp(taskID, of: requestID, in: channelID) }
        let joinsResults = next.isAnswer && !store.results(of: requestID).isEmpty
        let isCounted = next.isAnswer && leadRun(of: request, by: ownerID) != nil
        let checked = await check(ownerID, in: channelID, isCounted: isCounted, needsTools: !joinsResults)
        guard mayGoOn, let request = stillOpen(requestID), let task = store.task(taskID), let channel = store.channel(channelID),
            let question = store.message(request.questionID)
        else { return }
        let found: Ready
        switch checked {
        case .success(let ready): found = ready
        case .failure(let absence): return store.skipTask(task, absence, in: request)
        }
        let model = found.model
        guard let thread = try? store.makeWorkChat(for: task, in: channel, model: model, now: runner.now()),
            let chat = makeChat(thread, for: taskID, in: channelID, online: found.isOnline)
        else { return store.failTask(task, in: request) }
        let text = RunBudgetLogic.clip(question.content, tokens: ChannelRoom.forModel(model).message)
        if question.origin == MessageRecord.choiceOrigin { chat.fillOffered(text) } else { chat.input = text }
        guard chat.send() != nil, let reply = chat.messages.last(where: { $0.role == .assistant })?.id else {
            return store.failTask(task, in: request)
        }
        let planRun = task.isAnswer ? leadRun(of: request, by: ownerID) : nil
        let run = planRun ?? newRun(for: request, by: ownerID, model: model)
        run.modelRef = model.id
        do {
            try store.begin(run, writing: reply, now: runner.now())
        } catch {
            chat.stop()
            return store.failTask(task, in: request)
        }
        store.taskStarted(task, run, for: request)
        await finish(chat, taskID, runID: run.id, questionID: question.id, modelID: model.id, in: channelID)
    }

    /// A card waited when the app closed. The chat goes on from there and asks again.
    private func takeUp(_ taskID: String, of requestID: String, in channelID: String) async {
        guard let ownerID = store.task(taskID)?.ownerID else { return }
        let online = await runner.isOnline()
        _ = await runner.waitForTools(of: ownerID, online: online)
        let checked = await check(ownerID, in: channelID, isCounted: true, needsTools: false)
        guard mayGoOn, let request = stillOpen(requestID), let task = store.task(taskID), task.state == .waitingApproval else { return }
        guard case .success(let ready) = checked, let run = task.runID.flatMap(store.run), run.modelRef == ready.model.id,
            let thread = store.chat(ofTask: taskID),
            let chat = makeChat(thread, for: taskID, in: channelID, online: ready.isOnline), chat.isStreaming
        else {
            // The bot may not work here any more, or not with the model that it began with.
            if case .failure(let absence) = checked { store.noteAway([ownerID: absence], in: request) }
            if let id = task.runID { try? store.stopRun(id, now: runner.now()) }
            return store.failTask(task, in: request)
        }
        await finish(chat, taskID, runID: run.id, questionID: request.questionID, modelID: ready.model.id, takesUp: true, in: channelID)
    }

    private func finish(
        _ chat: ChatViewModel, _ taskID: String, runID: String, questionID: UUID, modelID: String, takesUp: Bool = false,
        in channelID: String
    ) async {
        let step = Going(isPlan: false, modelID: modelID) { [store = self.store] in
            store.cutShort(runID, AgentRunCut(question: questionID, lastRunAt: nil))
        }
        step.takesUp = takesUp
        going[channelID] = step
        let started = runner.now()
        let time = AgentRunTime(whenOver: { [weak self] in self?.cut(channelID) })
        let worked = store.task(taskID).flatMap { store.request($0.requestID) }?.workedSeconds ?? 0
        let seconds = min(taskSeconds, ChannelLimits.workSeconds - worked)
        let limit = Task { await Self.end(step, after: seconds) }
        await chat.finishReplying()
        limit.cancel()
        time.end()
        going[channelID] = nil
        store.taskEnded(taskID, wasCut: step.wasCut, seconds: runner.now().timeIntervalSince(started) - step.waited)
    }

    /// A model or a tool that hangs may not keep the channel at its step. The task fails then and is not tried again. Short sleeps
    /// are counted, so the time that a card is up, or that iOS holds the app, is not.
    private static func end(_ step: Going, after seconds: Double) async {
        var left = seconds
        while left > 0 {
            let pause = min(left, 1)
            guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
            if step.cards == 0 { left -= pause }
        }
        step.cut()
    }

    private func makeChat(_ thread: ThreadRecord, for taskID: String, in channelID: String, online: Bool) -> ChatViewModel? {
        guard let context = store.context else { return nil }
        let named = ChannelApprover(
            base: approver, asking: { [weak self] in self?.asker(taskID, in: channelID) },
            answered: { [weak self] in self?.answered(taskID, in: channelID) })
        let chat = ChatViewModel(
            thread: thread, context: context, registry: runner.registry, settings: runner.settings, models: runner.models,
            toolHost: runner.toolHost, approver: named, isOnline: { online }, skipsToolsOffline: runner.skipsToolsOffline,
            agents: store)
        chat.isForeground = false
        chat.subagentsEnabled = { false }
        return chat
    }

    // MARK: - Cards

    /// Nil when the request is over or has asked often enough, which counts as a no.
    private func asker(_ taskID: String, in channelID: String) -> ChannelAsker? {
        guard let step = going[channelID], let task = store.task(taskID), let request = stillOpen(task.requestID),
            let channel = store.channel(channelID), let thread = store.chat(ofTask: taskID),
            step.takesUp || request.cards < ChannelLimits.cards
        else { return nil }
        store.taskWaits(task, for: request, isNew: !step.takesUp)
        step.takesUp = false
        if step.cards == 0 { step.askedAt = runner.now() }
        step.cards += 1
        return ChannelAsker(
            channelID: channelID, channelName: channel.name, askedBy: task.askedByID.map(store.botName),
            readOutside: OutsideText.wasRead(in: thread))
    }

    private func answered(_ taskID: String, in channelID: String) {
        guard let step = going[channelID] else { return }
        step.cards -= 1
        guard step.cards == 0 else { return }
        step.waited += runner.now().timeIntervalSince(step.askedAt)
        if let task = store.task(taskID), let request = store.request(task.requestID) { store.taskGoesOn(task, for: request) }
    }
}
