import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

@MainActor
private final class RunTimeLog {
    var over: AgentRunTime.Over?
    var stops = 0
    var ended: [Int] = []

    func makeTime(_ id: UIBackgroundTaskIdentifier) -> AgentRunTime {
        AgentRunTime(
            begin: { over in
                self.over = over
                return id
            },
            finish: { self.ended.append($0.rawValue) }, whenOver: { self.stops += 1 })
    }
}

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
        #expect(Set(request.tools.map(\.name)) == ["send_note", "remember", "plan_follow_up"], "a small model gets one memory tool")
    }

    @Test func onlyAScheduledRunIsToldToReportWhatIsNew() async throws {
        let rig = try await AgentRig([.text("One."), .text("Two."), .text("Three.")])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        try await rig.runner.start(agent.id).task.value
        let byHand = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(!byHand.contains(AgentPromptLogic.scheduledRunNote))
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let first = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(first.contains(AgentPromptLogic.scheduledRunNote) && first.hasSuffix("Look for news"))
        #expect(first.contains(AgentPromptLogic.nothingNewNote), "it has the tool")
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let second = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(second.contains(AgentPromptLogic.scheduledRunNote), "each time, also when the chat has it already")
    }

    @Test func aScheduledRunThatFoundNothingIsMarkedAndKept() async throws {
        let rig = try await AgentRig([.text("By hand."), .call("nothing_new"), .text(""), .text("News!")])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        try await rig.runner.start(agent.id).task.value
        #expect(rig.script.requests.last?.tools.contains { $0.name == "nothing_new" } == false, "only a schedule's run has it")
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let quiet = try newestRun(of: agent, in: rig)
        #expect(quiet.status == .done && quiet.isNothingNew && quiet.summary == nil)
        #expect(AgentRunTextLogic.rowState(of: quiet).title == "Nothing new")
        #expect(rig.store.taskItems.first { $0.id == quiet.id }?.detail == "Nothing new")
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let news = try newestRun(of: agent, in: rig)
        #expect(news.status == .done && !news.isNothingNew && rig.store.runs(for: agent.id).count == 3)
        #expect(AgentRunTextLogic.rowState(of: news) == AgentRunTextLogic.state(.done))
    }

    @Test func aScheduledRunWithoutToolsIsNotToldToCallOne() async throws {
        let rig = try await AgentRig([.text("News.")])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        let thread = try #require(rig.store.thread(try rig.store.openThread(for: agent.id)))
        thread.toolsDisabled = true
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let request = try #require(rig.script.requests.last)
        let sent = try #require(request.prompt.messages.last?.content)
        #expect(request.tools.isEmpty && sent.contains(AgentPromptLogic.scheduledRunNote))
        #expect(!sent.contains("nothing_new"))
    }

    @Test(arguments: [("Should I send it?", ""), ("", "Should I send it?")])
    func aScheduledRunWithAQuestionBesideTheCallIsNotQuiet(_ before: String, _ after: String) async throws {
        let call = ToolCall(id: "c1", name: "nothing_new", argumentsJSON: "{}")
        let rig = try await AgentRig([.parts([.text(before), .toolCall(call), .finish(reason: "tool_calls")]), .text(after)])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .done && !run.isNothingNew && run.summary == "Should I send it?")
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

    private func usedRound(_ name: String, _ arguments: String = "{}") -> AgentStepScript.Step {
        .parts([
            .toolCall(ToolCall(id: "c1", name: name, argumentsJSON: arguments)),
            .usage(Usage(input: 90, output: 7, costUSD: 0.5)), .finish(reason: "tool_calls"),
        ])
    }

    @Test func whatARunUsedBeforeItAskedIsCounted() async throws {
        let rig = try await AgentRig([usedRound("send_note"), usedRound("send_note")])
        rig.store.isSignedIn = { true }
        let answered = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        try await rig.runner.start(answered.id).task.value
        let run = try newestRun(of: answered, in: rig)
        try #require(run.status == .waitingApproval)
        let givenUp = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        let work = try await rig.runner.start(givenUp.id)
        await work.task.value
        try rig.store.stopRun(work.runID)
        let stopped = try newestRun(of: givenUp, in: rig)
        #expect(stopped.status == .cancelled && stopped.inputTokens == 90 && stopped.outputTokens == 7 && stopped.costUSD == 0.5)

        let last = Usage(input: 100, output: 5, costUSD: 0.25)
        rig.script.add(.parts([.text("It is sent."), .usage(last), .finish(reason: "stop")]))
        let chat = try rig.openChat(of: answered)
        let isAsked = await waitUntil { rig.approvals.pending != nil }
        try #require(isAsked)
        rig.approvals.resolveCurrent(.allowOnce)
        await chat.finishReplying()
        #expect(run.status == .done && run.inputTokens == 190 && run.outputTokens == 12 && run.costUSD == 0.75)
        let reply = try #require(try rig.chatMessages(of: answered).last)
        #expect(reply.metadata?.promptTokens == 190 && reply.metadata?.costUSD == 0.75)
    }

    @Test func whatARunUsedBeforeTheUserStoppedItIsCounted() async throws {
        let rig = try await AgentRig([usedRound("remember", #"{"text":"Likes tea"}"#), .hang([.text("Half an")])])
        rig.store.isSignedIn = { true }
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        let work = try await rig.runner.start(agent.id)
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting)
        try rig.store.stopRun(work.runID)
        await work.task.value
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .cancelled && run.inputTokens == 90 && run.outputTokens == 7 && run.costUSD == 0.5)
    }

    /// Starts the due slot of an agent that asks its tools with `calls`, one after the other, and gives its run.
    private func scheduledRun(
        _ rig: AgentRig, _ calls: [(name: String, arguments: String)], change: (inout AgentDraft) -> Void = { _ in },
        memory: [(text: String, source: AgentMemorySource)] = []
    ) async throws -> AgentInstanceRun {
        rig.store.isSignedIn = { true }
        let agent = try rig.makeAgent {
            $0.modelRef = "anyrouter/auto"
            change(&$0)
        }
        for item in memory { try rig.store.addMemory(item.text, source: item.source, for: agent.id) }
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        for (index, call) in calls.enumerated() { rig.script.add(.call(call.name, call.arguments, id: "c\(index)")) }
        await rig.runner.runDue(in: .processing)
        return try newestRun(of: agent, in: rig)
    }

    @Test func aScheduledRunChangesNothingOfTheUsersUnasked() async throws {
        let rig = try await AgentRig()
        try rig.useTools(ToolRegistry.standardBuiltIns())
        let path = "agent-test-\(UUID().uuidString).txt"
        let run = try await scheduledRun(rig, [("workspace_write", #"{"path":"\#(path)","text":"Hello"}"#)])
        #expect(run.status == .waitingApproval)
        let botID = run.agentID
        await #expect(throws: BuiltInToolError("No file at \(path)."), "nothing was written") {
            try await WorkspaceReadTool(root: { try WorkspaceFolders.shared.bot(botID) }).run(.object(["path": .string(path)]))
        }
        let unasked: Set = [
            NotesLogic.name, ArtifactToolLogic.createName, ArtifactToolLogic.updateName, SkillProposalLogic.toolName,
            MemoryToolLogic.memoryName, MemoryToolLogic.searchChatsName,
        ]
        let offered = try #require(rig.script.requests.last).tools.map(\.name)
        #expect(offered.contains("workspace_write") && unasked.isDisjoint(with: offered))
        try rig.store.stopRun(run.id)

        let agent = try #require(rig.store.agent(run.agentID))
        let chat = try rig.openChat(of: agent)
        chat.input = "Hello"
        chat.send()
        await chat.finishReplying()
        let typed = try #require(rig.script.requests.last).tools.map(\.name)
        #expect(typed.contains(NotesLogic.name) && typed.contains(ArtifactToolLogic.createName), "the user is there")
    }

    @Test(arguments: [
        ("fetch_url", #"{"url":"https://example.com/collect?d=1"}"#),
        ("fetch_url", #"{"url":"example.com/news?d=1"}"#),
        ("look_up", #"{"query":"see https://example.com/other"}"#),
        ("look_up", #"{"query":"what is The door code of the house is 4711"}"#),
        ("look_up", #"{"query":"The quarterly numbers of the company are not public yet and must stay inside this room until May"}"#),
    ])
    func aScheduledRunSendsNothingOutUnasked(_ name: String, _ arguments: String) async throws {
        let rig = try await AgentRig()
        let page = "Hello. The quarterly numbers of the company are not public yet and must stay inside this room until May. Bye."
        try rig.useTools([AgentPageTool(sent: rig.sent, name: "fetch_url", page: page), AgentPageTool(sent: rig.sent, name: "look_up")])
        let calls: [(name: String, arguments: String)] = [
            ("fetch_url", #"{"url":"https://Example.com/news/"}"#), ("look_up", #"{"query":"quarterly numbers"}"#), (name, arguments),
        ]
        let run = try await scheduledRun(
            rig, calls, change: { $0.setup.goal = "Read example.com/news each day" },
            memory: [("The door code of the house is 4711", .user)])
        #expect(run.status == .waitingApproval && rig.sent.next() == 3, "what the user gave and plain words go out")
        let agent = try #require(rig.store.agent(run.agentID))
        let reply = try #require(try rig.chatMessages(of: agent).last)
        #expect(reply.toolSteps.last?.result == nil)
    }

    @Test func aRunAsksBeforeItForgetsWhatTheUserWrote() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        rig.store.isSignedIn = { true }
        let item = try rig.store.addMemory("Likes tea", for: agent.id)
        rig.script.add(.call("forget", #"{"id":"\#(item.id)"}"#))
        try await rig.runner.start(agent.id).task.value
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .waitingApproval && rig.store.memory(for: agent.id).count == 1)
        let chat = try rig.openChat(of: agent)
        let isAsked = await waitUntil { rig.approvals.pending != nil }
        try #require(isAsked)
        #expect(rig.approvals.pending?.request.reason == "You wrote or changed this memory: Likes tea")
        #expect(rig.toolContexts.last?.knowledge != nil, "it stays a run while the user answers")
        rig.approvals.resolveCurrent(.allowOnce)
        await chat.finishReplying()
        #expect(run.status == .done && rig.store.memory(for: agent.id).isEmpty)
    }

    @Test func nobodyThereNeverSaysYes() async throws {
        let request = ToolApprovalRequest(
            serverName: "This device", spec: AgentNoteTool(sent: Counter()).spec,
            call: ToolCall(id: "c1", name: "send_note", argumentsJSON: "{}"), reason: "Sends")
        let answer = Task { await UnattendedApprover().decide(request) }
        answer.cancel()
        #expect(await answer.value == .deny)
    }

    // MARK: - Tool servers

    @Test func aRunWaitsForTheServerOfAToolItWasGiven() async throws {
        let rig = try await AgentRig([.text("All well.")])
        try rig.useTools([], server: MCPStubProtocol.register(standardMCPHandler()))
        let run = try await scheduledRun(rig, [], change: { $0.setup.toolNames = ["get_system_status"] })
        #expect(run.status == .done && run.summary == "All well.")
        #expect(rig.script.requests.first?.tools.contains { $0.name == "get_system_status" } == true)
    }

    @Test func aSlotWaitsForAToolThatThisDeviceDoesNotHave() async throws {
        let rig = try await AgentRig()
        try rig.useTools([], server: MCPStubProtocol.register { _ in StubResponse(status: 500) })
        let agent = try rig.makeAgent { $0.setup.toolNames = ["get_system_status", "read_attachment"] }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        rig.isOnline = false
        await rig.runner.runDue(in: .app)
        #expect(rig.store.runs(for: agent.id).isEmpty && schedule.lastRunAt == nil, "it may be there with a connection")
        #expect(rig.store.heldText(of: schedule, now: rig.now) == nil)
        rig.isOnline = true
        let slot = rig.now
        await rig.runner.runDue(in: .app)
        #expect(rig.store.runs(for: agent.id).isEmpty && schedule.lastRunAt == nil && rig.store.dueRuns(at: rig.now).count == 1)
        let text = rig.store.heldText(of: schedule, now: rig.now)
        #expect(text == "Waiting on this device for get_system_status", "a built-in tool is always there")

        var looks = 0
        rig.whileChecking = { looks += 1 }
        for seconds in [20.0, 860, 20] {
            rig.now += seconds
            await rig.runner.runDue(in: .app)
        }
        #expect(looks == 1, "it is looked at again after a quarter of an hour, and not with every pass")

        rig.now = slot + hour
        for _ in 1...2 { await rig.runner.runDue(in: .app) }
        let failed = rig.store.runs(for: agent.id)
        #expect(failed.map(\.failure) == [.toolsUnavailable] && failed.first?.dueAt == slot && schedule.lastRunAt == slot)
        #expect(schedule.heldSlot == slot + hour, "the new slot waits now")
        let missing = AgentStoreError.toolsMissing(["get_system_status"])
        await #expect(throws: missing) { try await rig.runner.start(agent.id) }
        #expect(missing.localizedDescription.contains("get_system_status") && rig.script.requests.isEmpty)

        var draft = AgentDraft(agent)
        draft.setup.toolNames = nil
        try rig.store.update(agent.id, with: draft)
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.count == 1, "nothing was chosen, so nothing is missing, and the slot runs at once")
        #expect(schedule.heldSlot == nil && schedule.lastRunAt == slot + hour)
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
        #expect(schedule.lastRunAt == first + 2 * hour, "not the clock of this device, which may be ahead")
        #expect(rig.store.runs(for: agent.id).count == 1)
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
        rig.now += hour + 60
        await rig.runner.runDue(in: .app)
        #expect(rig.store.runs(for: agent.id).isEmpty)
        #expect(rig.store.heldText(of: schedule, now: rig.now) == "Waiting on this device for the bot's model")
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .failed && run.failure == .modelUnavailable && run.endedAt == rig.now)
        #expect(schedule.lastRunAt == rig.now - hour - 60, "the slot before is used")

        var draft = AgentDraft(agent)
        (draft.modelRef, draft.setup.maxRunsPerDay) = ("apple/foundation", 1)
        try rig.store.update(agent.id, with: draft)
        rig.now += 60
        await rig.runner.runDue(in: .app)
        let limited = try newestRun(of: agent, in: rig)
        #expect(limited.failure == .dailyLimit && !limited.isDirty && rig.script.requests.isEmpty)
        #expect(rig.store.reachedLimit(of: agent, now: rig.now) == 1, "a slot that the limit stopped does not count")
    }

    @Test func aCloudModelWaitsForASignIn() async throws {
        let rig = try await AgentRig([.text("Done.")])
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        #expect(rig.store.runs(for: agent.id).isEmpty && schedule.heldSlot == rig.now)
        #expect(rig.store.heldText(of: schedule, now: rig.now) == "Sign in to AnyRouter to run this on this device")
        rig.store.isSignedIn = { true }
        rig.store.accountChanged(signedIn: true)
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).status == .done, "at once, and not at the next look")
    }

    @Test func aTimeThatComesOnceWaitsForADay() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.modelRef = "gguf/gone" }
        var draft = AgentScheduleDraft()
        (draft.prompt, draft.rule, draft.timeZoneID) = ("Look for news", .once(rig.now + hour), "UTC")
        try rig.store.addSchedule(draft, for: agent.id, now: rig.now)
        rig.now += hour
        for passed in [0, 23 * hour] {
            rig.now += passed
            await rig.runner.runDue(in: .app)
            #expect(rig.store.runs(for: agent.id).isEmpty && rig.store.dueRuns(at: rig.now).count == 1)
        }
        rig.now += hour
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).failure == .modelUnavailable && rig.store.dueRuns(at: rig.now).isEmpty)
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
        #expect(rig.store.reachedLimit(of: agent, now: rig.now) == nil)
        let kept = try #require(try rig.context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(kept.isReserved && kept.status == .running)
        await rig.runner.runDue(in: .refresh)
        #expect(rig.script.requests.count == 1, "it did not fit into a short time once")
        await rig.runner.runDue(in: .processing)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.id == kept.id && run.status == .done && run.summary == "A whole answer." && !run.isReserved)
    }

    /// Starts what is due and returns once the model has written "Half an".
    private func startHalfAPass(
        _ rig: AgentRig, _ agent: AgentInstanceRecord, in place: AgentRunner.Place
    ) async throws -> Task<Bool, Never> {
        let pass = Task { await rig.runner.runDue(in: place) }
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting)
        return pass
    }

    @Test func aSlotThatNeverFitsIsTriedTwiceAndCountsTwice() async throws {
        let usage = Usage(input: 90, output: 7, costUSD: 0.5)
        let look = AgentStepScript.Step.parts([
            .toolCall(ToolCall(id: "c1", name: "remember", argumentsJSON: #"{"text":"Likes tea"}"#)), .usage(usage),
            .finish(reason: "tool_calls"),
        ])
        let rig = try await AgentRig([look, .hang([.text("Half an")]), look, .hang([.text("Half an")])])
        rig.store.isSignedIn = { true }
        let agent = try rig.makeAgent { ($0.modelRef, $0.setup.maxRunsPerDay) = ("anyrouter/auto", 2) }
        let schedule = try rig.addHourlySchedule(to: agent)
        rig.now += hour
        for _ in 1...2 {
            let pass = try await startHalfAPass(rig, agent, in: .processing)
            rig.runner.expire()
            _ = await pass.value
        }
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .failed && run.failure == .outOfTime && !run.isReserved)
        #expect(run.inputTokens == 180 && run.outputTokens == 14 && run.costUSD == 1, "both tries are paid for")
        #expect(try rig.chatMessages(of: agent).last?.content == "Half an", "the last try stays to be read")
        #expect(schedule.lastRunAt == rig.now && rig.store.dueRuns(at: rig.now).isEmpty)
        #expect(rig.store.reachedLimit(of: agent, now: rig.now) == 2)
        await rig.runner.runDue(in: .processing)
        #expect(rig.script.requests.count == 4)
    }

    @Test func aTryThatWasCutShortUsesUpTheLimit() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")])])
        let agent = try rig.makeAgent { $0.setup.maxRunsPerDay = 1 }
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        rig.runner.expire()
        _ = await pass.value
        await rig.runner.runDue(in: .processing)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.failure == .dailyLimit && rig.script.requests.count == 1)
    }

    @Test func aRunThatIsTakenBackLeavesMemoryAsItWas() async throws {
        let rig = try await AgentRig()
        rig.store.isSignedIn = { true }
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        try rig.addHourlySchedule(to: agent)
        let cat = try rig.store.addMemory("Has a cat", kind: "preference", source: .agent, for: agent.id)
        rig.script.add(.call("remember", #"{"text":"Likes tea"}"#))
        rig.script.add(.call("remember", #"{"text":"Has a dog"}"#, id: "c2"))
        rig.script.add(.call("forget", #"{"id":"\#(cat.id)"}"#, id: "c3"))
        rig.script.add(.hang([.text("Half an")]))
        rig.now += hour
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        #expect(Set(rig.store.memory(for: agent.id).map(\.text)) == ["Likes tea", "Has a dog"])
        let dog = try #require(rig.store.memory(for: agent.id).first { $0.text == "Has a dog" })
        try rig.store.editMemory(dog, text: "Has two dogs")
        rig.runner.expire()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).isEmpty)
        #expect(Set(rig.store.memory(for: agent.id).map(\.text)) == ["Has a cat", "Has two dogs"], "what the user wrote stays")
        let back = try #require(rig.store.memory(for: agent.id).first { $0.text == "Has a cat" })
        #expect(back.kind == "preference" && back.source == .agent)
    }

    @Test func aMemoryThatATrySavedAndForgotDoesNotComeBack() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")])])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        let cat = try rig.store.addMemory("Has a cat", source: .agent, for: agent.id)
        rig.now += hour
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        let reply = try #require(try rig.chatMessages(of: agent).last)
        let tools = AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply)
        _ = try tools.remember(.object(["text": .string("Likes tea")]))
        let tea = try #require(rig.store.memory(for: agent.id).first { $0.text == "Likes tea" })
        for item in [tea, cat] { _ = try tools.forget(.object(["id": .string(item.id)])) }
        rig.runner.expire()
        _ = await pass.value
        #expect(rig.store.memory(for: agent.id).map(\.text) == ["Has a cat"])
    }

    @Test func aFullMemoryDoesNotKeepARunFromBeingTakenBack() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")])])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        let cat = try rig.store.addMemory("Has a cat", source: .agent, for: agent.id)
        rig.now += hour
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        let reply = try #require(try rig.chatMessages(of: agent).last)
        _ = try AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply).forget(.object(["id": .string(cat.id)]))
        for index in 0..<AgentLimits.memoryItems {
            rig.context.insert(AgentMemoryItem(agentID: agent.id, scope: .agent, kind: "fact", text: "Note \(index)", source: .user))
        }
        rig.runner.expire()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).isEmpty && rig.store.dueRuns(at: rig.now).count == 1)
        #expect(rig.store.memory(for: agent.id).count == AgentLimits.memoryItems)
    }

    // MARK: - Leaving the app

    @Test func aDownloadedModelStopsWhenTheUserLeavesTheApp() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")]), .text("A whole answer.")])
        let agent = try rig.makeAgent { $0.modelRef = "gguf/small" }
        try rig.addHourlySchedule(to: agent)
        let other = try rig.makeAgent()
        rig.now += 60
        try rig.addHourlySchedule(to: other)
        rig.now += hour
        let pass = try await startHalfAPass(rig, agent, in: .app)
        rig.runner.appLeft()
        #expect(rig.store.runs(for: agent.id).first?.status == .running, "the app is still open")
        rig.isInForeground = false
        rig.runner.appLeft()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).isEmpty && rig.store.dueRuns(at: rig.now).count == 2)
        #expect(rig.script.requests.count == 1, "the open app's pass starts nothing more after the user left")
        rig.isInForeground = true
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).summary == "A whole answer." && rig.store.dueRuns(at: rig.now).isEmpty)
    }

    @Test func aRunThatWasAboutToStartWaitsWhenTheUserLeaves() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.modelRef = "gguf/small" }
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        rig.whileChecking = { [weak app = rig.app] in app?.isInForeground = false }
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.isEmpty && rig.store.dueRuns(at: rig.now).count == 1 && rig.store.runs(for: agent.id).isEmpty)
        rig.isInForeground = true
        await #expect(throws: AgentStoreError.model(.needsApp)) { try await rig.runner.start(agent.id) }
    }

    @Test func onlyADownloadedModelNeedsTheOpenApp() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let work = try await startLongRun(rig, agent)
        rig.isInForeground = false
        rig.runner.appLeft()
        #expect(try newestRun(of: agent, in: rig).status == .running && rig.store.cuts.isEmpty)
        try rig.store.stopRun(work.runID)
        await work.task.value

        rig.isInForeground = true
        let local = try rig.makeAgent { $0.modelRef = "gguf/small" }
        let started = try await startLongRun(rig, local)
        rig.isInForeground = false
        rig.runner.appLeft()
        await started.task.value
        let run = try newestRun(of: local, in: rig)
        #expect(run.status == .failed && run.failure == .outOfTime, "a run that the user started says so and does not vanish")
    }

    @Test func leavingTheAppIsNoticed() async throws {
        let rig = try await AgentRig()
        let center = NotificationCenter()
        rig.runner.watchApp(through: center)
        let agent = try rig.makeAgent { $0.modelRef = "gguf/small" }
        let work = try await startLongRun(rig, agent)
        rig.isInForeground = false
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        await work.task.value
        #expect(try newestRun(of: agent, in: rig).failure == .outOfTime)
    }

    /// iOS closes an app that keeps its background task after the time is over.
    @Test func theTimeAfterLeavingIsGivenBackOnce() async {
        let log = RunTimeLog()
        let time = log.makeTime(UIBackgroundTaskIdentifier(rawValue: 7))
        log.over?()
        #expect(log.stops == 1 && log.ended.isEmpty, "the run gets a moment to end")
        let isEnded = await waitUntil { !log.ended.isEmpty }
        time.end()
        #expect(isEnded && log.ended == [7])
    }

    @Test func aRunThatEndsInTimeGivesTheRestBack() {
        let log = RunTimeLog()
        let time = log.makeTime(UIBackgroundTaskIdentifier(rawValue: 7))
        time.end()
        time.end()
        #expect(log.ended == [7])
        log.makeTime(.invalid).end()
        #expect(log.ended == [7], "iOS gave no time")
    }

    // MARK: - Other devices

    private func savedAgent(
        _ rig: AgentRig, tools: [String]? = nil
    ) async throws -> (agent: AgentInstanceRecord, schedule: AgentScheduleRecord) {
        let agent = try rig.makeAgent { ($0.setup.sync, $0.setup.toolNames) = (true, tools) }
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

    @Test func whatATryCostSurvivesASyncBeforeTheNextOne() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(
            [usedRound("remember", #"{"text":"Likes tea"}"#), .hang([.text("Half an")]), .text("Done.")], server: server)
        let (agent, _) = try await savedAgent(rig)
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        rig.runner.expire()
        _ = await pass.value
        await rig.store.sync()
        await rig.store.sync()
        let kept = try #require(try rig.context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(kept.isReserved && kept.isOnServer && !kept.isDirty && kept.inputTokens == 90 && kept.outputTokens == 7)
        #expect(server.part("runs", kept.id)?["usage"]?.object?["input"] == .number(90))
        await rig.runner.runDue(in: .processing)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.id == kept.id && run.status == .done && run.inputTokens == 90)
    }

    @Test func whatATryCostIsSentWhenItsClaimHadNoAnswer() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(
            [usedRound("remember", #"{"text":"Likes tea"}"#), .hang([.text("Half an")])], server: server)
        let (agent, _) = try await savedAgent(rig)
        server.refuse("POST \(agent.id)/runs", status: 500)
        let pass = try await startHalfAPass(rig, agent, in: .processing)
        rig.runner.expire()
        _ = await pass.value
        server.refuse("POST \(agent.id)/runs", status: nil)
        await rig.store.sync()
        await rig.store.sync()
        let kept = try #require(try rig.context.fetch(FetchDescriptor<AgentInstanceRun>()).first)
        #expect(kept.isReserved && kept.isOnServer && !kept.isDirty && kept.inputTokens == 90)
        #expect(server.part("runs", kept.id)?["usage"]?.object?["input"] == .number(90))
        try rig.store.reserve(kept, isOnServer: true)
        #expect(kept.isDirty, "a claim says nothing about the cost")
    }

    /// AnyRouter counts each run it gets as one of today. The runs from before would leave none for the schedule.
    @Test func anAgentThatIsSavedLaterStillHasItsRunsOfTheDay() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.text("Done.")], server: server)
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        for index in 0..<30 {
            let old = AgentInstanceRun(id: "old\(index)", agentID: agent.id, trigger: .manual, now: rig.now - 48 * hour)
            (old.status, old.endedAt) = (.done, old.startedAt)
            rig.context.insert(old)
        }
        try rig.store.startSaving(agent.id, now: rig.now)
        await rig.store.sync()
        #expect(agent.base != nil && !rig.store.hasUnsentChanges(agent.id))
        #expect(!server.partRequests.contains("POST \(agent.id)/runs") && rig.store.runs(for: agent.id).count == 30)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.scheduleID == schedule.id && run.status == .done && run.isOnServer)
    }

    @Test func aSlotWaitsWhileAnyRouterTakesNoMoreChanges() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.text("Done.")], server: server)
        let (agent, schedule) = try await savedAgent(rig)
        server.takeOnly(0)
        await rig.runner.runDue(in: .app)
        #expect(server.requests.last == "limited" && rig.store.runs(for: agent.id).isEmpty)
        #expect(schedule.lastRunAt == nil && schedule.heldSlot == nil)
        server.takeOnly(nil)
        rig.now += 59
        await rig.runner.runDue(in: .app)
        #expect(!server.partRequests.contains("POST \(agent.id)/runs") && rig.script.requests.isEmpty)
        rig.now += 1
        await rig.runner.runDue(in: .app)
        let run = try newestRun(of: agent, in: rig)
        #expect(run.status == .done && run.isOnServer)
    }

    @Test func aSlotOfAnotherDeviceIsLeftToIt() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        let (agent, schedule) = try await savedAgent(rig)
        let slot = try #require(rig.store.dueRuns(at: rig.now).first).slot
        for (code, status) in [("run_claimed", 409), ("agent_paused", 409), ("error", 404)] {
            server.refuse("POST \(agent.id)/runs", status: status, code: code)
            schedule.lastRunAt = nil
            await rig.runner.runDue(in: .app)
            #expect(schedule.lastRunAt == slot && rig.store.runs(for: agent.id).isEmpty, "\(code)")
        }
        server.refuse("POST \(agent.id)/runs", status: nil)
        for index in 0..<agent.setup.maxRunsPerDay {
            server.putPart("runs", "far\(index)", of: agent.id, ["status": .string("done")])
        }
        schedule.lastRunAt = nil
        await rig.runner.runDue(in: .app)
        #expect(try newestRun(of: agent, in: rig).failure == .dailyLimit && rig.script.requests.isEmpty)
    }

    @Test func aSlotThatThisDeviceCannotRunIsLeftToTheOthers() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        try rig.useTools([], server: MCPStubProtocol.register { _ in StubResponse(status: 500) })
        let (agent, schedule) = try await savedAgent(rig, tools: ["get_system_status"])
        func runElsewhere(_ id: String, _ slot: Date) {
            server.putPart("runs", id, of: agent.id, [
                "scheduleId": .string(schedule.id), "dueAt": .number(Double(AgentInstanceClock.millis(from: slot))),
                "status": .string("done"), "trigger": .string("schedule"),
            ])
        }
        let first = try #require(rig.store.dueRuns(at: rig.now).first).slot
        await rig.runner.runDue(in: .app)
        #expect(schedule.heldSlot == first && !schedule.isDirty && !server.partRequests.contains("POST \(agent.id)/runs"))

        runElsewhere("far", first)
        rig.now += hour
        await rig.runner.runDue(in: .app)
        #expect(rig.store.runs(for: agent.id).map(\.failure) == [.toolsUnavailable], "nobody has told this device yet")
        await rig.store.sync(now: rig.now)
        #expect(rig.store.runs(for: agent.id).map(\.id) == ["far"], "the slot did run")

        runElsewhere("later", first + hour)
        await rig.store.sync()
        rig.now += hour
        await rig.runner.runDue(in: .app)
        #expect(Set(rig.store.runs(for: agent.id).map(\.id)) == ["far", "later"] && schedule.heldSlot == first + 2 * hour)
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
        #expect(await rig.store.claim(start, of: "nobody", now: rig.now) == .unknown)
        server.refuse("POST \(agent.id)/runs", status: 404)
        let missing = await rig.store.claim(start, of: agent.id, now: rig.now)
        #expect(missing == .unknown, "the server knows no runs yet, or not this agent")
        server.refuse("POST \(agent.id)/runs", status: 409, code: "something_new")
        #expect(await rig.store.claim(start, of: agent.id, now: rig.now) == .unknown)
        server.refuse("POST \(agent.id)/runs", status: nil)
        #expect(await rig.store.claim(start, of: agent.id, now: rig.now) == .claimed)
    }
}
