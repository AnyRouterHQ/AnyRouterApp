import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentRunnerTests {
    private let hour: TimeInterval = 3_600

    private func newestRun(of agent: AgentInstanceRecord, in rig: AgentRig) throws -> AgentInstanceRun {
        try #require(rig.store.runs(for: agent.id).first)
    }

    /// Starts a run whose model writes until it is stopped, and returns once its words are in the chat.
    private func startLongRun(_ rig: AgentRig, _ agent: AgentInstanceRecord) async throws -> AgentRunner.Work {
        rig.script.add(.hang([.text("Working")]))
        let work = try await rig.runner.start(agent.id)
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content.isEmpty) == false }
        try #require(isWriting)
        return work
    }

    // MARK: - Run now

    @Test func aRunWorksInTheAgentsChatWithItsGoalMemoryAndTools() async throws {
        let usage = Usage(input: 90, output: 7)
        let rig = try await AgentRig([.parts([.text(" Two stories. "), .usage(usage), .finish(reason: "stop")])])
        let agent = try rig.makeAgent()
        try rig.store.addMemory("Likes sports", for: agent.id)
        rig.store.startRun = { [rig] id in _ = try await rig.runner.start(id) }
        #expect(rig.store.canRunNow)
        try await rig.store.runNow(agent.id)
        let run = try newestRun(of: agent, in: rig)
        let isDone = await waitUntil { run.status.isFinal }
        #expect(isDone && run.status == .done && run.trigger == .manual && run.failure == nil)
        #expect(run.summary == "Two stories." && run.modelRef == "apple/foundation")
        #expect(run.inputTokens == 90 && run.outputTokens == 7 && run.toolCalls == 0 && run.costUSD == nil)
        #expect(run.deviceID == rig.store.deviceID && run.deviceName?.isEmpty == false && run.endedAt != nil && run.isDirty)
        let messages = try rig.chatMessages(of: agent)
        #expect(messages.map(\.role) == [.user, .assistant] && messages.last?.id == run.messageID)
        #expect(messages.first?.content == AgentRunnerLogic.manualPrompt)
        let request = try #require(rig.script.requests.first)
        #expect(request.prompt.system?.contains("Sum up the news") == true)
        #expect(request.prompt.messages.last?.content.contains("- Likes sports") == true)
        #expect(Set(request.tools.map(\.name)) == ["send_note", "remember"], "a small model gets one memory tool")
    }

    @Test func aRunSaysWhyItCannotStart() async throws {
        let rig = try await AgentRig()
        await #expect(throws: AgentStoreError.notFound) { try await rig.runner.start("nobody") }
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        await #expect(throws: AgentStoreError.model(.signedOut)) { try await rig.runner.start(agent.id) }
        rig.store.isSignedIn = { true }
        rig.isOnline = false
        await #expect(throws: AgentStoreError.model(.offline)) { try await rig.runner.start(agent.id) }
        rig.isOnline = true
        rig.settings.cloudSharingAccepted = false
        await #expect(throws: AgentStoreError.model(.notAllowed)) { try await rig.runner.start(agent.id) }
        try rig.store.pause(agent.id)
        await #expect(throws: AgentStoreError.paused) { try await rig.runner.start(agent.id) }
        #expect(rig.store.runs(for: agent.id).isEmpty && rig.script.requests.isEmpty)
    }

    @Test func anAgentHasALimitOfRunsInADay() async throws {
        let rig = try await AgentRig([.text("One."), .text("Two.")])
        let agent = try rig.makeAgent { $0.setup.maxRunsPerDay = 1 }
        try await rig.runner.start(agent.id).task.value
        await #expect(throws: AgentStoreError.dailyLimit(1)) { try await rig.runner.start(agent.id) }
        rig.now += 24 * hour
        try await rig.runner.start(agent.id).task.value
        #expect(rig.store.runs(for: agent.id).map(\.summary) == ["Two.", "One."])
    }

    @Test func aRunPastItsToolLimitIsNotCalledDone() async throws {
        let rig = try await AgentRig([.call("remember", #"{"text":"Likes tea"}"#), .text("Saved it.")])
        let agent = try rig.makeAgent { $0.setup.maxToolRounds = 1 }
        try await rig.runner.start(agent.id).task.value
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .failed && run.failure == .toolRoundLimit && run.summary == "Saved it." && run.toolCalls == 1)
        #expect(rig.store.memory(for: agent.id).map(\.text) == ["Likes tea"])
    }

    @Test func oneRunAtATimeAndItCanBeStopped() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let work = try await startLongRun(rig, agent)
        await #expect(throws: AgentStoreError.busy) { try await rig.runner.start(agent.id) }
        let chat = try rig.openChat(of: agent)
        chat.input = "And the weather?"
        #expect(chat.send() == nil && chat.errorMessage?.contains("working in this chat") == true)
        #expect(chat.input == "And the weather?", "the user's words stay in the field")
        try rig.store.stopRun(work.runID)
        await work.task.value
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .cancelled && rig.store.occupation(of: agent.id) == nil)
        #expect(try rig.chatMessages(of: agent).last?.content == "Working", "what it wrote so far stays")
        chat.input = "And the weather?"
        #expect(chat.send() != nil)
        await chat.finishReplying()
    }

    @Test func deletingTheAgentStopsItsRunAndKeepsTheChat() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let work = try await startLongRun(rig, agent)
        try rig.store.delete(agent.id)
        await work.task.value
        let messages = Set(try rig.context.fetch(FetchDescriptor<MessageRecord>()).map(\.id))
        #expect(messages.count == 2 && LiveReplies.shared.ids.isDisjoint(with: messages))
        #expect(try rig.context.fetchCount(FetchDescriptor<AgentInstanceRun>()) == 0)
        #expect(try rig.context.fetch(FetchDescriptor<ThreadRecord>()).map(\.agentID) == [nil])
    }

    // MARK: - Approvals

    @Test func aRunThatHasToAskWaitsAndGoesOnInTheChat() async throws {
        let rig = try await AgentRig([
            .parts([.text("Let me send it. "), .toolCall(ToolCall(id: "c1", name: "send_note", argumentsJSON: "{}")), .finish(reason: nil)])
        ])
        let agent = try rig.makeAgent()
        try await rig.runner.start(agent.id).task.value
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .waitingApproval && rig.store.waitingAgentIDs == [agent.id])
        let reply = try #require(try rig.chatMessages(of: agent).last)
        #expect(reply.content == "Let me send it. " && reply.toolSteps.map(\.id) == ["c1"] && reply.toolSteps.first?.result == nil)
        #expect(rig.sent.next() == 1, "nothing was sent")
        await #expect(throws: AgentStoreError.waitsForAnswer) { try await rig.runner.start(agent.id) }

        rig.script.add(.text("It is sent."))
        let chat = try rig.openChat(of: agent)
        let isAsked = await waitUntil { rig.approvals.pending?.request.call.id == "c1" }
        try #require(isAsked)
        chat.leave()
        await chat.finishReplying()
        #expect(chat.isParked && run.status == .waitingApproval, "leaving the chat is not an answer")
        let isCardGone = await waitUntil { rig.approvals.pending == nil }
        try #require(isCardGone)

        let again = try rig.openChat(of: agent)
        let isAskedAgain = await waitUntil { rig.approvals.pending?.request.call.id == "c1" }
        try #require(isAskedAgain)
        rig.approvals.resolveCurrent(.allowOnce)
        await again.finishReplying()
        #expect(reply.toolSteps.first?.result?.text == "sent 2" && reply.content == "Let me send it. It is sent.")
        #expect(run.status == .done && rig.store.waitingCount == 0 && run.toolCalls == 1)
    }

    @Test func aRunThatWaitsCanBeGivenUp() async throws {
        let rig = try await AgentRig([.call("send_note")])
        let agent = try rig.makeAgent()
        let work = try await rig.runner.start(agent.id)
        await work.task.value
        try rig.store.stopRun(work.runID)
        #expect(rig.store.occupation(of: agent.id) == nil && rig.store.waitingCount == 0)
        let reply = try #require(try rig.chatMessages(of: agent).last)
        #expect(reply.failure == nil && reply.toolSteps.first?.result?.text == ToolRowLogic.cancelledText)
        let chat = try rig.openChat(of: agent)
        #expect(chat.phase == .idle && rig.approvals.pending == nil, "the question does not come back")
    }

    @Test func nobodyThereNeverSaysYes() async throws {
        let request = ToolApprovalRequest(
            serverName: "This device", spec: AgentNoteTool(sent: Counter()).spec,
            call: ToolCall(id: "c1", name: "send_note", argumentsJSON: "{}"), reason: "Sends")
        let answer = Task { await UnattendedApprover().decide(request) }
        answer.cancel()
        #expect(await answer.value == .deny)
    }

    // MARK: - Accounts

    @Test func anAgentOfAnotherAccountWorksInNoWay() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.call("send_note")], server: server)
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        try await rig.runner.start(agent.id).task.value
        let waiting = try newestRun(of: agent, in: rig)
        try #require(waiting.status == .waitingApproval)
        rig.now += hour
        let cases: [(block: AgentStoreError, account: String?)] = [(.accountUnknown, nil), (.otherAccount, "user_b")]
        for (block, account) in cases {
            agent.accountID = nil
            if let account {
                server.signIn(account)
                await rig.store.sync()
            }
            #expect(rig.store.dueRuns(at: rig.now).count == 1)
            agent.accountID = "user_a"
            #expect(rig.store.accountBlock(agent.id) == block)
            await #expect(throws: block) { try await rig.runner.start(agent.id) }
            #expect(rig.store.dueRuns(at: rig.now).isEmpty && AgentEntityQuery.all(in: rig.store, isShown: true).isEmpty)
            let chat = try rig.openChat(of: agent)
            #expect(chat.phase == .idle && rig.approvals.pending == nil, "the run that waits does not go on")
            chat.input = "Hello"
            #expect(chat.send() == nil && chat.errorMessage == block.localizedDescription)
        }
        #expect(rig.script.requests.count == 1 && waiting.status == .waitingApproval)
        agent.accountID = "user_b"
        let chat = try rig.openChat(of: agent)
        let isAsked = await waitUntil { rig.approvals.pending != nil }
        #expect(isAsked, "its own account goes on")
        chat.leave()
        await chat.finishReplying()
    }

    @Test func anotherSignInStopsWhatAgentsWrite() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let work = try await startLongRun(rig, agent)
        rig.store.accountChanged(signedIn: false)
        await work.task.value
        #expect(try newestRun(of: agent, in: rig).status == .cancelled && rig.store.occupation(of: agent.id) == nil)
    }

    // MARK: - Schedules

    @Test func aDueSlotRunsOnceWithItsPrompt() async throws {
        let rig = try await AgentRig([.text("One."), .text("Two.")])
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        #expect(await rig.runner.runDue(in: .app) == false)
        let first = rig.now + hour
        rig.now += 3 * hour + 60
        async let one = rig.runner.runDue(in: .app)
        async let two = rig.runner.runDue(in: .app)
        let both = await [one, two]
        #expect(both == [true, true], "the second call waits for the same pass")
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .done && run.trigger == .schedule && run.scheduleID == schedule.id)
        #expect(run.dueAt == first + 2 * hour, "slots that were missed count once")
        #expect(schedule.lastRunAt == rig.now && rig.store.runs(for: agent.id).count == 1)
        #expect(try rig.chatMessages(of: agent).first?.content == "Look for news")
        #expect(await rig.runner.runDue(in: .app) == false)
        try rig.store.pause(agent.id)
        rig.now += hour
        #expect(await rig.runner.runDue(in: .app) == false, "a paused agent rests")
    }

    @Test func anAgentThatIsBusyKeepsItsSlotForLater() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        let work = try await startLongRun(rig, agent)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        #expect(schedule.lastRunAt == nil && rig.store.runs(for: agent.id).count == 1)
        try rig.store.stopRun(work.runID)
        await work.task.value
        await rig.runner.runDue(in: .app)
        #expect(schedule.lastRunAt == rig.now && rig.store.runs(for: agent.id).count == 2)
    }

    @Test func aDownloadedModelWaitsForTheAppOrUsesTheFallback() async throws {
        let rig = try await AgentRig([.text("One."), .text("Two.")])
        let agent = try rig.makeAgent { $0.modelRef = "gguf/small" }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        await rig.runner.runDue(in: .processing)
        #expect(schedule.lastRunAt == nil && rig.store.runs(for: agent.id).isEmpty)
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).modelRef == "gguf/small")

        var draft = AgentDraft(agent)
        draft.setup.fallbackModelRef = "apple/foundation"
        try rig.store.update(agent.id, with: draft)
        rig.now += hour
        await rig.runner.runDue(in: .processing)
        #expect(try newestRun(of: agent, in: rig).modelRef == "apple/foundation" && rig.store.runs(for: agent.id).count == 2)
        let thread = rig.store.thread(try rig.store.openThread(for: agent.id))
        #expect(thread?.modelID == "gguf/small", "the chat keeps its own model")
    }

    @Test func aSlotThatCannotRunSaysWhy() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.modelRef = "gguf/gone" }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .failed && run.failure == .modelUnavailable && schedule.lastRunAt == rig.now && run.endedAt == rig.now)

        var draft = AgentDraft(agent)
        (draft.modelRef, draft.setup.maxRunsPerDay) = ("apple/foundation", 1)
        try rig.store.update(agent.id, with: draft)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let limited = try newestRun(of: agent, in: rig)
        #expect(limited.failure == .dailyLimit && !limited.isDirty && rig.script.requests.isEmpty)
        #expect(rig.store.reachedLimit(of: agent, now: rig.now) == 1, "a slot that the limit stopped does not count")
    }

    // MARK: - Background time

    @Test func aRunThatIOSCutsShortStartsOverLater() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")]), .text("A whole answer.")])
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        let pass = Task { await rig.runner.runDue(in: .refresh) }
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting)
        rig.runner.expire()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).isEmpty && rig.store.runs(for: agent.id).isEmpty)
        #expect(schedule.lastRunAt == nil && rig.store.dueRuns(at: rig.now).count == 1)
        let kept = try #require(try rig.context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(kept.isReserved && kept.status == .running)
        await rig.runner.runDue(in: .refresh)
        #expect(rig.script.requests.count == 1, "it did not fit into a short time once")
        await rig.runner.runDue(in: .processing)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.id == kept.id && run.status == .done && run.summary == "A whole answer." && !run.isReserved)
    }

    // MARK: - Other devices

    private func savedAgent(_ rig: AgentRig) async throws -> (agent: AgentInstanceRecord, schedule: AgentScheduleRecord) {
        let agent = try rig.makeAgent { $0.setup.sync = true }
        let schedule = try rig.addHourlySchedule(to: agent)
        await rig.store.sync()
        try #require(agent.base != nil && schedule.baseUpdatedAt != nil)
        rig.now += hour
        return (agent, schedule)
    }

    @Test func aSlotIsAskedForBeforeItRuns() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.text("Done.")], server: server)
        let (agent, schedule) = try await savedAgent(rig)
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        let sent = try #require(server.part("runs", run.id))
        #expect(sent["scheduleId"] == .string(schedule.id) && sent["status"] == .string("running") && run.isOnServer)
        #expect(run.status == .done && run.isDirty)
        await rig.store.sync()
        #expect(server.part("runs", run.id)?["status"] == .string("done"))
    }

    @Test func aSlotOfAnotherDeviceIsLeftToIt() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        let (agent, schedule) = try await savedAgent(rig)
        for (code, status) in [("run_claimed", 409), ("agent_paused", 409), ("error", 404)] {
            server.refuse("POST \(agent.id)/runs", status: status, code: code)
            schedule.lastRunAt = nil
            await rig.runner.runDue(in: .app)
            #expect(schedule.lastRunAt == rig.now && rig.store.runs(for: agent.id).isEmpty, "\(code)")
        }
        server.refuse("POST \(agent.id)/runs", status: 409, code: "agent_run_limit")
        schedule.lastRunAt = nil
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).failure == .dailyLimit && rig.script.requests.isEmpty)
    }

    @Test func aSlotRunsWhenAnyRouterDoesNotAnswer() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.text("One."), .text("Two.")], server: server)
        let (agent, _) = try await savedAgent(rig)
        server.refuse("POST \(agent.id)/runs", status: 500)
        await rig.runner.runDue(in: .app)
        let first = try newestRun(of: agent, in: rig)
        #expect(first.summary == "One." && !first.isOnServer)
        rig.now += hour
        rig.isOnline = false
        let asked = server.partRequests.count
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).summary == "Two." && server.partRequests.count == asked)
    }

    @Test func aClaimNeedsAnAgentThatAnyRouterHas() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        let (agent, _) = try await savedAgent(rig)
        let start = AgentInstanceRun(id: "r1", agentID: agent.id, trigger: .manual).start
        #expect(await rig.store.claim(start, of: "nobody") == .unknown)
        server.refuse("POST \(agent.id)/runs", status: 404)
        #expect(await rig.store.claim(start, of: agent.id) == .unknown, "the server knows no runs yet, or not this agent")
        server.refuse("POST \(agent.id)/runs", status: 409, code: "something_new")
        #expect(await rig.store.claim(start, of: agent.id) == .unknown)
        server.refuse("POST \(agent.id)/runs", status: nil)
        #expect(await rig.store.claim(start, of: agent.id) == .claimed)
    }
}
