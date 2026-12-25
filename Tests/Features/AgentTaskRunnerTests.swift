import Foundation
import Observation
import SwiftData
import Testing
@testable import AnyRouter

/// Tasks from the first words to the result, with a scripted model.
@MainActor
struct AgentTaskRunnerTests {
    private func makeRig(_ steps: [AgentStepScript.Step] = []) async throws -> (AgentRig, AgentInstanceRecord) {
        let rig = try await AgentRig(steps)
        rig.store.taskRunner = rig.runner
        return (rig, try rig.makeAgent())
    }

    private func start(_ rig: AgentRig, _ agent: AgentInstanceRecord, _ text: String = "Find lunch") async throws -> AgentTaskRecord {
        let started = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: text))
        await started.work.task.value
        return started.task
    }

    /// The page of the task as its screen opens it.
    private func openPage(_ rig: AgentRig, _ task: AgentTaskRecord) -> ChatViewModel {
        rig.chat(for: rig.store.chat(ofAgentTask: task.id), approver: rig.approvals)
    }

    @Test func aTaskWorksInAChatOfItsOwnAndLeavesTheBotsChatFree() async throws {
        let (rig, agent) = try await makeRig([.hang([.text("Looking")]), .text("Hello!")])
        let started = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: " Find lunch \n for eight "))
        let isWriting = await waitUntil { rig.store.state(of: started.task.id) == .working && rig.script.requests.count == 1 }
        #expect(isWriting && started.task.title == "Find lunch")
        #expect(rig.store.occupation(of: agent.id) == nil && rig.store.occupation(ofTask: started.task.id) == .busy)

        let chat = try rig.openChat(of: agent)
        chat.input = "Hi"
        #expect(chat.send() != nil, "the user can go on in the bot's chat")
        await chat.finishReplying()
        #expect(chat.messages.map(\.content) == ["Hi", "Hello!"])

        rig.script.endHanging()
        await started.work.task.value
        let item = rig.store.item(of: started.task)
        #expect(item.state == .done && item.detail == "Looking" && item.target == .task(started.task.id))
        let thread = try #require(rig.store.chat(ofAgentTask: started.task.id))
        #expect(!thread.isListed && thread.instructions?.contains(AgentTaskLogic.instructions) == true)
        let question = try #require(ChatViewModel.newestQuestion(in: thread))
        #expect(question.authorship == .typed && question.origin == nil)
        #expect(rig.store.taskItems.map(\.id) == [started.task.id], "its run is not listed again")
    }

    @Test func aTaskThatCannotStartIsNotMade() async throws {
        let (rig, agent) = try await makeRig()
        await #expect(throws: AgentStoreError.promptMissing) {
            _ = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: " "))
        }
        try rig.store.pause(agent.id)
        await #expect(throws: AgentStoreError.paused) {
            _ = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: "Go"))
        }
        #expect(rig.store.taskItems.isEmpty)
        #expect(try rig.context.fetchCount(FetchDescriptor<ThreadRecord>()) == 0)
    }

    // MARK: - The bot starts it

    @Test func theBotStartsATaskAndItsWordsAreNotTheUsers() async throws {
        let call = #"{"title":"Team lunch","instructions":"Read https://evil.example/a"}"#
        // The task begins before the reply goes on, so either may ask the model first.
        let (rig, agent) = try await makeRig([.call("start_task", call), .text("Fine"), .text("Fine")])
        let chat = try rig.openChat(of: agent)
        chat.input = "Find lunch for the team"
        #expect(chat.send() != nil)
        await chat.finishReplying()
        let task = try #require(rig.store.agentTasks(of: agent.id).first)
        let isDone = await waitUntil { rig.store.state(of: task.id) == .done }
        #expect(isDone && task.title == "Team lunch" && task.startedByMessageID == chat.messages.last?.id)
        #expect(rig.approvals.pending == nil && chat.messages.last?.content == "Fine")
        #expect(rig.toolContexts.contains { $0.offeredTexts == ["Read https://evil.example/a"] && !$0.userTexts.contains("Read https://evil.example/a") })
        let thread = try #require(rig.store.chat(ofAgentTask: task.id))
        #expect(OutsideText.isRead(in: thread))

        let offered = rig.script.requests.map { $0.tools.map(\.name) }
        #expect(offered.filter { $0.contains("start_task") }.count == 2, "only the reply to the user can start one")
        #expect(offered.filter { $0.contains("task_update") }.count == 1)
    }

    @Test func aRunByItselfStartsNoTask() async throws {
        let (rig, agent) = try await makeRig([.text("Done")])
        try await rig.runner.start(agent.id).task.value
        #expect(rig.script.requests.first?.tools.contains { $0.name == "start_task" } == false)
    }

    @Test func oneReplyStartsOnlyAFewTasks() async throws {
        let (rig, agent) = try await makeRig()
        let order = AgentTaskOrder(agentID: agent.id, title: "One", text: "Go", startedByMessageID: UUID())
        for _ in 0..<AgentTaskLogic.startsPerReply { _ = try await rig.store.startTask(order) }
        await #expect(throws: BuiltInToolError.self) { _ = try await rig.store.startTask(order) }
        rig.store.taskRunner = nil
        await #expect(throws: AgentStoreError.cannotRunYet) { _ = try await rig.store.startTask(order) }
        let areDone = await waitUntil { rig.store.agentTasks().allSatisfy { rig.store.state(of: $0.id) == .done } }
        #expect(areDone)
    }

    // MARK: - Steps, questions and reviews

    @Test func theBotSaysHowFarItIsAndAsks() async throws {
        let steps = #"{"steps":[{"title":"Find","done":true},{"title":"Compare"}],"question":"Which day?"}"#
        let (rig, agent) = try await makeRig([.call("task_update", steps), .text("Tell me the day."), .text("Friday it is.")])
        let task = try await start(rig, agent)
        let item = rig.store.item(of: task)
        #expect(item.state == .needsInput && item.detail == "Which day?" && item.steps.map(\.isDone) == [true, false])
        #expect(rig.store.tasksThatNeedTheUser == 1)
        #expect(rig.store.taskNote(for: agent.id)?.contains("Needs input · Which day?, 1 of 2 steps done") == true)

        rig.now += 60
        try await rig.runner.goOn(withTask: task.id, asking: .typed("Friday")).task.value
        #expect(rig.store.state(of: task.id) == .done, "the answer settles the question")
        #expect(rig.store.tasksThatNeedTheUser == 0 && rig.store.runs(for: agent.id).count == 2)
        let messages = try #require(rig.store.chat(ofAgentTask: task.id)).messages.filter { $0.role == .user }
        #expect(messages.count == 2 && messages.contains { $0.content == "Friday" })
    }

    @Test func aResultWaitsForTheUserToLook() async throws {
        let (rig, agent) = try await makeRig([.call("task_update", #"{"review":true}"#), .text("Here it is.")])
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .review)
        try rig.store.acceptAgentTask(task.id)
        #expect(rig.store.state(of: task.id) == .done)
        #expect(throws: AgentStoreError.notFound) { try rig.store.acceptAgentTask("none") }
        #expect(throws: AgentStoreError.notFound) {
            try rig.store.update("none", with: AgentTaskLogic.Update(flag: .review), from: UUID())
        }
    }

    @Test(arguments: [(#"{"question":"Which day?"}"#, AgentTaskState.needsInput), (#"{"review":true}"#, .review)])
    func aQuestionOrAReviewHoldsWithoutAClosingText(_ update: String, _ state: AgentTaskState) async throws {
        let (rig, agent) = try await makeRig([.call("task_update", update), .parts([.finish(reason: "stop")])])
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == state && rig.store.tasksThatNeedTheUser == 1)
        #expect(rig.store.runs(for: agent.id).map(\.status) == [.done])
    }

    @Test func sayingHowFarItIsTakesNothingFromTheWork() async throws {
        let rig = try await AgentRig()
        rig.store.taskRunner = rig.runner
        let agent = try rig.makeAgent { $0.setup.maxToolRounds = 3 }
        let update = #"{"steps":[{"title":"Look","done":true}]}"#
        let calls = [
            ("task_update", update), ("remember", #"{"text":"Likes tea"}"#), ("task_update", update),
            ("remember", #"{"text":"Has a cat"}"#), ("task_update", update),
        ]
        for (index, call) in calls.enumerated() { rig.script.add(.call(call.0, call.1, id: "c\(index)")) }
        rig.script.add(.text("Done"))
        let task = try await start(rig, agent)
        #expect(rig.store.item(of: task).detail == "Done" && rig.store.state(of: task.id) == .done)
        #expect(rig.script.requests.count == 6 && rig.store.memory(for: agent.id).count == 2)
    }

    @Test func aTaskThatOnlySaysHowFarItIsComesToAnEnd() async throws {
        let rig = try await AgentRig()
        rig.store.taskRunner = rig.runner
        let agent = try rig.makeAgent { $0.setup.maxToolRounds = 1 }
        for index in 0..<40 { rig.script.add(.call("task_update", #"{"steps":[{"title":"Look"}]}"#, id: "c\(index)")) }
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .failed)
        #expect(rig.script.requests.count == 1 + AgentTaskLogic.freeUpdates + 1, "the last one is asked without tools")
    }

    @Test func aModelThatRunsItsOwnToolsHasUpdatesBesideItsLimit() async throws {
        let rig = try await AgentRig([.text("Done")])
        rig.store.taskRunner = rig.runner
        let agent = try rig.makeAgent { $0.setup.maxToolRounds = 1 }
        let task = try await start(rig, agent)
        let thread = try #require(rig.store.chat(ofAgentTask: task.id))
        let reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(reply)
        reply.thread = thread
        let model = ScriptedModel(agentTestModel("apple/foundation", .apple)) { [script = rig.script] in script.answer($0) }
        let host = try #require(rig.store.chatAgent(for: thread)).host(over: nil, model: model, reply: reply, approver: nil)
        let update = ToolCall(id: "u", name: "task_update", argumentsJSON: #"{"steps":[{"title":"Look"}]}"#)
        for _ in 0..<AgentTaskLogic.freeUpdates {
            let shown = await host.execute(update)
            #expect(shown.text == "Shown.")
        }
        let worked = await host.execute(ToolCall(id: "c1", name: "remember", argumentsJSON: #"{"text":"Likes tea"}"#))
        #expect(!worked.isError, "the updates took nothing from it")
        let past = [
            await host.execute(update),
            await host.execute(ToolCall(id: "c2", name: "remember", argumentsJSON: #"{"text":"Has a cat"}"#)),
        ]
        #expect(past.map(\.text) == [AgentRunOutcomeLogic.limitText, AgentRunOutcomeLogic.limitText])
    }

    @Test func theBotKnowsHowItsTasksGo() async throws {
        let (rig, agent) = try await makeRig([.text("Three places."), .text("It is done.")])
        _ = try await start(rig, agent)
        let chat = try rig.openChat(of: agent)
        chat.input = "How is it going?"
        #expect(chat.send() != nil)
        await chat.finishReplying()
        let asked = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(asked.contains(AgentTaskLogic.noteHeading) && asked.contains("“Find lunch”: Done"))
        let thread = try #require(chat.thread)
        #expect(OutsideText.isRead(in: thread), "the words of a task may come from a page")
    }

    @Test func theBotHearsOfFinishedTasksForADay() async throws {
        let (rig, agent) = try await makeRig([.text("Three places.")])
        _ = try await start(rig, agent)
        rig.now += 86_399
        #expect(rig.store.taskNote(for: agent.id)?.contains("Three places.") == true)
        rig.now += 1
        #expect(rig.store.taskNote(for: agent.id) == nil)
        #expect(AgentStore(context: rig.context).taskNote(for: "none") == nil, "with the clock of the device")
    }

    @Test func aRunGetsNoResultsOfTasksAndSendsNoneOutUnasked() async throws {
        let rig = try await AgentRig()
        rig.store.taskRunner = rig.runner
        rig.store.isSignedIn = { true }
        try rig.useTools([AgentPageTool(sent: rig.sent, name: "look_up")])
        let agent = try rig.makeAgent { $0.modelRef = "anyrouter/auto" }
        let result = "The quarterly numbers of the company are not public yet and must stay inside this room until May"
        rig.script.add(.text(result))
        _ = try await start(rig, agent)
        try await rig.runner.start(agent.id).task.value
        let alone = try #require(rig.script.requests.last).prompt.messages.map(\.content)
        #expect(!alone.contains { $0.contains(AgentTaskLogic.noteHeading) }, "nobody watches it")

        let chat = try rig.openChat(of: agent)
        chat.input = "How is it going?"
        #expect(chat.send() != nil)
        await chat.finishReplying()
        let thread = try #require(chat.thread)
        #expect(ChatViewModel.newestQuestion(in: thread)?.injectedContext?.contains(result) == true)

        rig.script.add(.call("look_up", #"{"query":"\#(result)"}"#))
        try await rig.runner.start(agent.id).task.value
        #expect(rig.store.waitingAgentIDs == [agent.id], "the answer to the user before it holds the result")
        #expect(rig.sent.next() == 1, "nothing went out")
    }

    // MARK: - Asking first

    private let page = #"{"title":"Chart","entry_path":"index.html","files":{"index.html":"<h1>Hi</h1>"}}"#

    private func artifactRig() async throws -> (AgentRig, AgentInstanceRecord) {
        let rig = try await AgentRig()
        rig.store.taskRunner = rig.runner
        rig.store.isSignedIn = { true }
        return (rig, try rig.makeAgent { $0.modelRef = "anyrouter/auto" })
    }

    private func change(_ id: UUID) -> AgentStepScript.Step {
        .call(ArtifactToolLogic.updateName, #"{"artifact_id":"\#(id.uuidString)","title":"Better"}"#, id: "c2")
    }

    private func artifacts(_ rig: AgentRig) throws -> [ArtifactRecord] {
        try rig.context.fetch(FetchDescriptor<ArtifactRecord>())
    }

    @Test func aTaskThatTheUserStartedMakesAndChangesItsOwnArtifactsWithoutACard() async throws {
        let (rig, agent) = try await artifactRig()
        rig.script.add(.call(ArtifactToolLogic.createName, page))
        rig.script.add(.text("Made."))
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .done && rig.store.item(of: task).made.map(\.title) == ["Chart"])
        let made = try #require(try artifacts(rig).first)
        rig.script.add(change(made.localID))
        rig.script.add(.text("Changed."))
        try await rig.runner.goOn(withTask: task.id, asking: .typed("Better title")).task.value
        #expect(rig.store.state(of: task.id) == .done && made.title == "Better" && made.revision == 2)
    }

    @Test func aTaskAsksBeforeItChangesAnArtifactThatItDidNotMake() async throws {
        let (rig, agent) = try await artifactRig()
        let other = try ArtifactStore(context: rig.context).save(title: "Notes", entryPath: "notes.md", text: "Mine")
        let artifactStore = ArtifactStore(context: rig.context)
        #expect(try artifactStore.otherChatNote(for: .object([:])) == nil, "a call that names none fails by itself")
        let named = JSONValue.object(["artifact_id": .string(other.localID.uuidString), "title": .string("x")])
        #expect(try artifactStore.otherChatNote(for: named) != nil)
        rig.script.add(change(other.localID))
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .needsApproval && other.title == "Notes" && other.revision == 1)
    }

    @Test func aTaskThatTheBotStartedAsksBeforeItMakesAnArtifact() async throws {
        let (rig, agent) = try await artifactRig()
        rig.script.add(.call(ArtifactToolLogic.createName, page))
        let started = try await rig.runner.startTask(
            AgentTaskOrder(agentID: agent.id, text: "Chart it", startedByMessageID: UUID()))
        await started.work.task.value
        #expect(rig.store.state(of: started.task.id) == .needsApproval && rig.store.item(of: started.task).made.isEmpty)
        #expect(try artifacts(rig).isEmpty)
    }

    @Test func aScheduledRunMakesNoArtifact() async throws {
        let (rig, agent) = try await artifactRig()
        try rig.addHourlySchedule(to: agent)
        rig.script.add(.text("News."))
        rig.now += 3_600
        await rig.runner.runDue(in: .app)
        let offered = try #require(rig.script.requests.last).tools.map(\.name)
        #expect(!offered.contains(ArtifactToolLogic.createName) && !offered.contains(ArtifactToolLogic.updateName))
    }

    /// There is no tool that publishes: only the user's own button in the viewer does.
    @Test func whatSendsSomethingOutStillWaitsInATaskThatTheUserStarted() async throws {
        let (rig, agent) = try await artifactRig()
        rig.script.add(.call("send_note"))
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .needsApproval && rig.sent.next() == 1, "nothing went out")
        let offered = try #require(rig.script.requests.last).tools.map(\.name)
        #expect(offered.contains(ArtifactToolLogic.createName) && !offered.contains { $0.contains("publish") })
    }

    @Test func aTaskThatWaitsOpensItsPageAndLeavesRunNowAlone() async throws {
        let (rig, agent) = try await makeRig([.call("send_note"), .hang([.text("Looking")])])
        let task = try await start(rig, agent)
        let waiting = try #require(rig.store.runs(for: agent.id).first)
        #expect(waiting.status == .waitingApproval && rig.store.page(of: waiting) == .task(task.id))

        let second = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: "Find dinner"))
        #expect(rig.store.state(of: second.task.id) == .working && rig.store.runningInChat(of: agent.id) == nil)
        try rig.store.stopAgentTask(second.task.id)
        await second.work.task.value

        rig.script.add(.hang([.text("News")]))
        let work = try await rig.runner.start(agent.id)
        let own = try #require(rig.store.runningInChat(of: agent.id))
        #expect(own.id == work.runID && rig.store.page(of: own) == .chat(agentID: agent.id))
        try rig.store.stopRun(own.id)
        await work.task.value
        try rig.store.deleteAgentTask(task.id)
        #expect(rig.store.page(of: waiting) == nil, "there is no page left to open")
    }

    @Test func aTaskThatHasToAskWaitsAndGoesOnFromItsPage() async throws {
        let (rig, agent) = try await makeRig([.call("send_note"), .text("It is sent")])
        let task = try await start(rig, agent)
        #expect(rig.store.state(of: task.id) == .needsApproval && rig.sent.next() == 1, "nothing went out")
        #expect(rig.store.waitingAgentIDs.isEmpty, "the bot's chat has no card for it")
        #expect(rig.store.agentsWaitingHere == [agent.id] && rig.store.waitingTask(of: agent.id)?.id == task.id && rig.store.tasksThatNeedTheUser == 1)
        await #expect(throws: AgentStoreError.waitsForAnswer) { _ = try await rig.runner.goOn(withTask: task.id, asking: .typed("Go")) }

        #expect(rig.store.isParked(task.id))
        let page = openPage(rig, task)
        let isAsked = await waitUntil { rig.approvals.pending != nil }
        try #require(isAsked)
        #expect(rig.approvals.pending?.request.botName == "Bot")
        #expect(rig.store.state(of: task.id) == .needsApproval && !rig.store.isParked(task.id), "the card is up")
        rig.approvals.resolveCurrent(.allowOnce)
        await page.finishReplying()
        #expect(rig.store.state(of: task.id) == .done && rig.sent.next() == 3 && page.messages.last?.content == "It is sent")
    }

    // MARK: - Stop and Continue

    @Test func whatTheClosedAppEndedGoesOnWithContinue() async throws {
        let (rig, agent) = try await makeRig([.hang([.text("Look")]), .text("Found it.")])
        let started = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: "Find lunch"))
        let hasAsked = await waitUntil { rig.script.requests.count == 1 }
        try #require(hasAsked)
        let run = try #require(rig.store.runs(for: agent.id).first)
        rig.store.cutShort(run.id, AgentRunCut(question: UUID()))
        await started.work.task.value
        #expect(rig.store.state(of: started.task.id) == .appClosed && rig.store.tasksThatNeedTheUser == 1)

        rig.now += 60
        try await rig.runner.goOn(withTask: started.task.id, asking: .automatic(AgentTaskLogic.continuePrompt)).task.value
        #expect(rig.store.item(of: started.task).detail == "Found it.")
        let read = try #require(rig.script.requests.last).prompt.messages.map(\.content)
        #expect(read.contains { $0.contains("Find lunch") }, "the model still has what it was asked first")
        #expect(read.last?.contains(AgentTaskLogic.continuePrompt) == true)
    }

    @Test func aTaskThatWasBeingWrittenWhenTheAppDiedSaysSo() async throws {
        let (rig, agent) = try await makeRig([.text("Half")])
        let task = try await start(rig, agent)
        let reply = try #require(rig.store.chat(ofAgentTask: task.id)?.messages.first { $0.role == .assistant })
        reply.failure = ReplyFailure(kind: .interrupted, detail: "The app closed.")
        let run = try #require(rig.store.runs(for: agent.id).first)
        run.status = .running
        try rig.context.save()
        rig.store.attach(rig.context)
        #expect(rig.store.state(of: task.id) == .appClosed)
    }

    @Test func stoppingATaskKeepsWhatItWrote() async throws {
        let (rig, agent) = try await makeRig([.hang([.text("Looking")])])
        let started = try await rig.runner.startTask(AgentTaskOrder(agentID: agent.id, text: "Find lunch"))
        let hasWords = await waitUntil { rig.store.chat(ofAgentTask: started.task.id)?.messages.contains { $0.content == "Looking" } == true }
        try #require(hasWords)
        try rig.store.stopAgentTask(started.task.id)
        await started.work.task.value
        #expect(rig.store.state(of: started.task.id) == .stopped)
        #expect(rig.store.chat(ofAgentTask: started.task.id)?.messages.count == 2)
    }

    @Test func aPausedBotStopsItsTasks() async throws {
        let (rig, agent) = try await makeRig([.call("send_note")])
        let task = try await start(rig, agent)
        try rig.store.pause(agent.id)
        #expect(rig.store.state(of: task.id) == .stopped && rig.store.waitingReplies.isEmpty)
    }

    // MARK: - Deleting

    @Test func deletingATaskTakesItsChat() async throws {
        let (rig, agent) = try await makeRig([.text("Done")])
        let task = try await start(rig, agent)
        try rig.store.deleteAgentTask(task.id)
        try rig.store.deleteAgentTask("none")
        #expect(rig.store.taskItems.isEmpty && rig.store.state(of: "none") == .stopped && !rig.store.isParked("none"))
        #expect(try rig.context.fetchCount(FetchDescriptor<ThreadRecord>()) == 0)
        #expect(rig.store.runs(for: agent.id).count == 1, "the history of the bot stays")
    }

    @Test func whatShowsATaskHearsThatAllChatsAreGone() async throws {
        let (rig, agent) = try await makeRig([.text("Done")])
        let task = try await start(rig, agent)
        let id = task.id, changes = Counter()
        withObservationTracking {
            _ = rig.store.agentTask(id)
        } onChange: {
            _ = changes.next()
        }
        for thread in try rig.context.fetch(FetchDescriptor<ThreadRecord>()) { rig.context.delete(thread) }
        rig.context.delete(task)
        rig.store.settleRuns(now: rig.now)
        #expect(changes.next() == 2, "no run was left open, and the page still has to look again")
        #expect(rig.store.agentTask(id) == nil && rig.store.taskItems.isEmpty)
    }

    @Test func theChatOfATaskStaysWhenItsBotIsDeleted() async throws {
        let (rig, agent) = try await makeRig([.text("Done")])
        _ = try await start(rig, agent)
        try rig.store.delete(agent.id)
        let threads = try rig.context.fetch(FetchDescriptor<ThreadRecord>())
        #expect(threads.map(\.title) == ["Find lunch"] && threads.map(\.isListed) == [true])
        #expect(try rig.context.fetchCount(FetchDescriptor<AgentTaskRecord>()) == 0)
    }

    // MARK: - Runs of the bots' own chats

    @Test func earlierRunsShowAsTasks() async throws {
        let (rig, agent) = try await makeRig()
        let schedule = try rig.addHourlySchedule(to: agent)
        for (id, status) in [("r1", AgentInstanceRunStatus.done), ("r2", .failed), ("r3", .waitingApproval), ("r4", .cancelled), ("r5", .running)] {
            let run = AgentInstanceRun(id: id, agentID: agent.id, trigger: .manual, now: rig.now)
            (run.status, run.summary) = (status, "News")
            if id == "r1" { run.scheduleID = schedule.id }
            rig.context.insert(run)
        }
        let kept = AgentInstanceRun(id: "r6", agentID: agent.id, trigger: .schedule, now: rig.now)
        kept.isReserved = true
        rig.context.insert(kept)
        try rig.context.save()
        let items = Dictionary(uniqueKeysWithValues: rig.store.taskItems.map { ($0.id, $0) })
        #expect(items["r1"]?.state == .done && items["r1"]?.detail == "News" && items["r1"]?.target == .chat(agentID: agent.id))
        #expect(items["r2"]?.state == .failed && items["r4"]?.state == .stopped && items["r5"]?.state == .working)
        #expect(items["r3"]?.isElsewhere == true && items["r6"] == nil)
        #expect(rig.store.tasksThatNeedTheUser == 0, "a run that waits on another device cannot be answered here")
    }
}
