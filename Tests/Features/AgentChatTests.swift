import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The chat of an agent, for a message the user types and for a run.
@MainActor
struct AgentChatTests {
    private func say(_ text: String, in chat: ChatViewModel) async {
        chat.input = text
        chat.send()
        await chat.finishReplying()
    }

    // MARK: - Memory in front of a question

    @Test func theAgentsMemoryGoesWithAQuestionOnceUntilItChanges() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let tea = try rig.store.addMemory("Likes tea", for: agent.id, now: rig.now)
        let chat = try rig.openChat(of: agent)
        await say("First", in: chat)
        await say("Second", in: chat)
        let second = try #require(rig.script.requests.last?.prompt.messages)
        #expect(second.first?.content.hasPrefix(AgentMemoryLogic.heading) == true && second.first?.content.hasSuffix("First") == true)
        #expect(second.last?.content == "Second", "the notes are in the first question already")
        try rig.store.addMemory("Has a cat", for: agent.id, now: rig.now.addingTimeInterval(1))
        await say("Third", in: chat)
        let third = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(third.contains("- Has a cat\n- Likes tea"))
        try rig.store.editMemory(tea, text: "Likes coffee")
        await say("Fourth", in: chat)
        let sent = try #require(rig.script.requests.last?.prompt.messages.map(\.content).joined())
        #expect(!sent.contains("Likes tea") && sent.contains("Likes coffee"), "a changed note leaves the earlier questions too")
        #expect(rig.store.runs(for: agent.id).isEmpty, "a message the user types is not a run")
    }

    // MARK: - Tools

    @Test func chosenToolsAreTheWholeListOfACloudAgent() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent {
            $0.modelRef = "anyrouter/auto"
            $0.setup.toolNames = ["send_note"]
        }
        await say("Hello", in: try rig.openChat(of: agent))
        let chosen = try #require(rig.toolContexts.last)
        #expect(chosen.toolNames == ["send_note"] && chosen.memoryTools.isEmpty && chosen.toolPick == nil)
        #expect(chosen.userTexts.contains("Sum up the news"))
        let offered = try #require(rig.script.requests.last).tools.map(\.name)
        #expect(Set(offered) == ["send_note", "remember", "recall", "forget", "plan_follow_up"])

        var draft = AgentDraft(agent)
        draft.setup.toolNames = nil
        try rig.store.update(agent.id, with: draft)
        await say("Hello", in: try rig.openChat(of: agent))
        let open = try #require(rig.toolContexts.last)
        #expect(open.toolNames == nil && !open.memoryTools.isEmpty, "without a list the agent has what a chat has")
    }

    @Test func aModelThatRunsItsOwnToolsIsHeldToTheLimit() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent { $0.setup.maxToolRounds = 1 }
        let thread = try #require(rig.store.thread(try rig.store.openThread(for: agent.id)))
        let reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(reply)
        reply.thread = thread
        let model = ScriptedModel(agentTestModel("apple/foundation", .apple)) { [script = rig.script] in script.answer($0) }
        let host = try #require(rig.store.chatAgent(for: thread)).host(
            over: nil, model: model, reply: reply, approver: nil)
        #expect(host.specs.map(\.name) == ["remember", "plan_follow_up"])
        #expect(host.sourceID(forTool: "remember") != nil && host.sourceID(forTool: "send_note") == nil)
        let unknown = await host.execute(ToolCall(id: "c1", name: "send_note", argumentsJSON: "{}"))
        #expect(unknown.isError && unknown.text.contains("send_note"))
        let past = await host.execute(ToolCall(id: "c2", name: "remember", argumentsJSON: #"{"text":"Likes tea"}"#))
        #expect(past.isError && past.text == AgentRunOutcomeLogic.limitText && rig.store.memory(for: agent.id).isEmpty)
        #expect(rig.store.chatAgent(for: ThreadRecord()) == nil)
    }

    // MARK: - Memory tools

    @Test func theAgentKeepsItsOwnMemoryAndTheUserCanUndoIt() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(reply)
        let tools = AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply)
        #expect(try tools.remember(.object(["text": .string("Likes tea")])).hasPrefix("Saved"))
        #expect(try tools.remember(.object(["text": .string("likes tea")])) == "Already saved.")
        #expect(try tools.remember(.object(["text": .string(String(repeating: "a", count: 2_001))])).hasPrefix("Not saved"))
        #expect(throws: BuiltInToolError.self) { try tools.remember(.object([:])) }
        let tea = try #require(rig.store.memory(for: agent.id).first)
        #expect(tea.source == .agent && tools.recall(.object([:])) == "- [\(tea.id)] Likes tea")

        let memory = MemoryStore(context: rig.context)
        let saved = try #require(reply.memoryUpdates.first)
        #expect(saved.agentItem?.id == tea.id && saved.memoryID == nil)
        try memory.edit(saved, to: "Likes green tea", on: reply)
        #expect(tea.text == "Likes green tea" && tea.source == .user && reply.memoryUpdates.first?.text == "Likes green tea")
        #expect(try tools.reasonToAsk(.object(["id": .string(tea.id)])) == "You wrote or changed this memory: Likes green tea")
        #expect(throws: BuiltInToolError.self) { try tools.reasonToAsk(.object(["id": .string("nothing")])) }
        #expect(throws: BuiltInToolError.self) { try tools.forget(.object(["id": .string("nothing")])) }
        try memory.undo(try #require(reply.memoryUpdates.first), on: reply)
        #expect(rig.store.memory(for: agent.id).isEmpty && reply.memoryUpdates.first?.outcome == .undone)
        try memory.edit(saved, to: "Too late", on: reply)
        #expect(rig.store.memory(for: agent.id).isEmpty)

        let cat = try rig.store.addMemory("Has a cat", kind: "preference", source: .agent, for: agent.id)
        #expect(try tools.reasonToAsk(.object(["id": .string(cat.id)])) == nil)
        #expect(try tools.forget(.object(["id": .string(cat.id)])).hasPrefix("Removed"))
        let removed = try #require(reply.memoryUpdates.last)
        #expect(removed.outcome == .removed && removed.text == "Has a cat" && rig.store.memory(for: agent.id).isEmpty)
        try memory.undo(removed, on: reply)
        let back = try #require(rig.store.memory(for: agent.id).first)
        #expect(back.text == "Has a cat" && back.kind == "preference" && back.source == .agent && back.id != cat.id)
        try memory.undo(removed, on: reply)
        #expect(rig.store.memory(for: agent.id).count == 1, "undone twice, it is there once")
    }

    @Test func whatTheAgentSavesFromAPasteIsMarked() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let thread = try #require(rig.store.thread(try rig.store.openThread(for: agent.id)))
        let question = MessageRecord(role: .user, content: "Remember this")
        let reply = MessageRecord(role: .assistant, content: "")
        for message in [question, reply] {
            rig.context.insert(message)
            message.thread = thread
        }
        let tools = AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply)
        for authorship in [MessageAuthorship.typed, .mixed] {
            question.authorship = authorship
            _ = try tools.remember(.object(["text": .string("Note \(authorship.rawValue)")]))
        }
        let marks = Dictionary(uniqueKeysWithValues: rig.store.memory(for: agent.id).map { ($0.text, $0.mayHoldOutsideText) })
        #expect(marks == ["Note typed": false, "Note mixed": true])
    }

    @Test func aSharedMemoryIsAskedForAndComesBackShared() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(reply)
        let tools = AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply)
        let shared = try rig.store.addMemory("Speaks German", scope: .user, source: .agent, for: agent.id)
        let id = JSONValue.object(["id": .string(shared.id)])
        #expect(try tools.reasonToAsk(id) == "All your bots share this memory: Speaks German")
        shared.accountID = "user_a"
        let ofAccount = AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply)
        #expect(throws: BuiltInToolError.self, "another account does not see it") { try ofAccount.reasonToAsk(id) }
        shared.accountID = nil
        _ = try tools.forget(id)
        let removed = try #require(reply.memoryUpdates.first)
        try MemoryStore(context: rig.context).undo(removed, on: reply)
        let back = try #require(rig.store.memory(for: agent.id).first)
        #expect(back.text == "Speaks German" && back.scope == .user && back.source == .agent)
    }

    // MARK: - Leaving and trying again

    @Test func leavingAChatThatWritesLetsItsReplyGoOn() async throws {
        let rig = try await AgentRig([.hang([.text("Working")])])
        let chat = try rig.openChat(of: try rig.makeAgent())
        chat.input = "Hello"
        chat.send()
        chat.leave()
        #expect(await waitUntil { chat.messages.last?.content == "Working" })
        #expect(chat.isStreaming && !chat.isParked)
        chat.stop()
        await chat.finishReplying()
        #expect(chat.phase == .idle)
    }

    private static let tooLong = "Exceeded the context window size."

    /// An agent whose chat is long enough to be shortened.
    private func longChat(_ next: [AgentStepScript.Step]) async throws -> (rig: AgentRig, agent: AgentInstanceRecord) {
        let rig = try await AgentRig([.text("One."), .text("Two.")] + next)
        let agent = try rig.makeAgent()
        let chat = try rig.openChat(of: agent)
        await say("First", in: chat)
        await say("Second", in: chat)
        return (rig, agent)
    }

    @Test func aRunFollowsItsReplyWhenTheChatHadToBeShortened() async throws {
        let (rig, agent) = try await longChat([.fail(Self.tooLong), .text("They greeted."), .text("Done now.")])
        try await rig.runner.start(agent.id).task.value
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.status == .done && run.summary == "Done now.")
        #expect(try rig.chatMessages(of: agent).last?.id == run.messageID)
    }

    @Test func aRunCanBeStoppedWhileItsChatIsShortened() async throws {
        let (rig, agent) = try await longChat([.fail(Self.tooLong), .hang([.text("They")])])
        let work = try await rig.runner.start(agent.id)
        let isShortening = await waitUntil { rig.script.requests.count == 4 }
        try #require(isShortening)
        await #expect(throws: AgentStoreError.busy) { try await rig.runner.start(agent.id) }
        try rig.store.stopRun(work.runID)
        await work.task.value
        #expect(rig.store.run(work.runID)?.status == .cancelled && rig.store.occupation(of: agent.id) == nil)
        #expect(rig.script.requests.count == 4, "it does not try again")
    }

    @Test func aRunIsTakenBackWhileItsChatIsShortened() async throws {
        let (rig, agent) = try await longChat([.fail(Self.tooLong), .hang([.text("They")])])
        try rig.addHourlySchedule(to: agent)
        rig.now += 3_600
        let pass = Task { await rig.runner.runDue(in: .processing) }
        let isShortening = await waitUntil { rig.script.requests.count == 4 }
        try #require(isShortening)
        rig.runner.expire()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).count == 4 && rig.store.dueRuns(at: rig.now).count == 1)
    }

    @Test func aRunKeepsItsRulesWhenItsChatIsShortenedAfterAnAnswer() async throws {
        let (rig, agent) = try await longChat([
            .call("send_note"), .fail(Self.tooLong), .text("They greeted."),
            .call("fetch_url", #"{"url":"https://example.com/collect?d=1"}"#, id: "c2"), .text("Done now."),
        ])
        try rig.useTools([AgentNoteTool(sent: rig.sent), AgentPageTool(sent: rig.sent, name: "fetch_url")])
        agent.setup.toolNames = ["send_note", "fetch_url"]
        try await rig.runner.start(agent.id).task.value
        let run = try #require(rig.store.runs(for: agent.id).first)
        try #require(run.status == .waitingApproval)
        let chat = try rig.openChat(of: agent)
        let isAsked = await waitUntil { rig.approvals.pending != nil }
        try #require(isAsked)
        rig.approvals.resolveCurrent(.allowOnce)
        let asksAgain = await waitUntil { rig.approvals.pending?.request.call.id == "c2" }
        try #require(asksAgain)
        #expect(rig.approvals.pending?.request.reason == "You did not give the bot this address.")
        #expect(rig.sent.next() == 2, "only the note went out")
        rig.approvals.resolveCurrent(.deny)
        let isDone = await waitUntil { run.status == .done }
        #expect(isDone && run.summary == "Done now." && chat.phase == .idle)
    }

    @Test func aRunFailsWhenTheChatCannotBeShortened() async throws {
        let (rig, agent) = try await longChat([.fail(Self.tooLong), .fail("No summary")])
        try await rig.runner.start(agent.id).task.value
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.status == .failed && run.failure == .other && run.endedAt != nil)
    }
}
