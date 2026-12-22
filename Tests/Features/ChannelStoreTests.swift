import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct ChannelStoreTests {
    private func draft(_ ids: [String], lead: String? = nil) -> ChannelDraft {
        var draft = ChannelDraft()
        (draft.name, draft.topic, draft.leadID) = (" Trip ", "Lisbon", lead ?? ids.first)
        for id in ids { draft.members[id] = ChannelMember(since: .distantPast) }
        return draft
    }

    private func bots(_ count: Int, in rig: AgentRig) throws -> [String] {
        try (0..<count).map { index in try rig.makeAgent { $0.name = "Bot \(index)" }.id }
    }

    @Test func aChannelHasTwoToFourBotsAndALead() async throws {
        let rig = try await AgentRig()
        let ids = try bots(5, in: rig)
        let channel = try rig.store.createChannel(draft(Array(ids.prefix(4)), lead: ids[1]), now: rig.now)
        #expect(channel.name == "Trip" && channel.memberIDs.first == ids[1] && channel.memberIDs.count == 4)
        #expect(channel.setup.members[ids[0]]?.since == rig.now, "it joined now, whatever the form said")
        #expect(channel.setup.moneyLimitUSD == 0.1)
        #expect(throws: ChannelStoreError.memberCount) { try rig.store.createChannel(draft(ids)) }
        #expect(throws: ChannelStoreError.memberCount) { try rig.store.createChannel(draft([ids[0]])) }
        #expect(throws: ChannelStoreError.memberCount) { try rig.store.createChannel(draft([ids[0], "gone"])) }
        #expect(throws: ChannelStoreError.leadMissing) { try rig.store.createChannel(draft([ids[0], ids[1]], lead: ids[2])) }
        var unnamed = draft([ids[0], ids[1]])
        unnamed.name = " "
        #expect(throws: ChannelStoreError.nameMissing) { try rig.store.createChannel(unnamed) }
        unnamed.name = String(repeating: "x", count: 121)
        #expect(throws: AgentStoreError.tooLong(limit: 120)) { try rig.store.createChannel(unnamed) }
        #expect(rig.store.channels.map(\.id) == [channel.id])
    }

    @Test func whoComesLaterSeesNothingFromBefore() async throws {
        let rig = try await AgentRig()
        let ids = try bots(3, in: rig)
        let channel = try rig.store.createChannel(draft([ids[0], ids[1]]), now: rig.now)
        let first = try rig.store.addRequest("First", in: channel.id, now: rig.now)
        #expect(rig.store.request(first.id)?.status == .queued && rig.store.channelThread(channel.id)?.messages.map(\.content) == ["First"])
        let joined = rig.now
        rig.now += 60
        var changed = ChannelDraft(channel)
        #expect(changed.name == "Trip" && changed.leadID == ids[0])
        changed.members[ids[2]] = ChannelMember(since: .distantPast)
        changed.members[ids[1]]?.allowsCloud = true
        try rig.store.updateChannel(channel.id, with: changed, now: rig.now)
        let members = channel.setup.members
        #expect(members[ids[0]]?.since == joined)
        #expect(members[ids[1]]?.since == rig.now, "the user agreed to what is written from now on")
        #expect(members[ids[2]]?.since == rig.now)
        try rig.store.updateChannel(channel.id, with: ChannelDraft(channel), now: rig.now + 60)
        #expect(channel.setup.members == members, "nothing new, so nobody joins again")

        rig.now += 60
        let second = try rig.store.addRequest("Second", in: channel.id, now: rig.now)
        let question = try #require(rig.store.channelThread(channel.id)?.messages.first { $0.id == second.questionID })
        func seen(_ id: String) throws -> [String] {
            rig.store.messages(besides: question, for: try #require(channel.setup.members[id])).map(\.content)
        }
        #expect(try seen(ids[0]) == ["First"] && seen(ids[2]) == [])
        var open = ChannelDraft(channel)
        open.members[ids[2]]?.canSeeEarlier = true
        try rig.store.updateChannel(channel.id, with: open, now: rig.now)
        #expect(try seen(ids[2]) == ["First"])
        let late = MessageRecord(role: .assistant, content: "Late answer", createdAt: rig.now + 5)
        rig.context.insert(late)
        late.thread = question.thread
        #expect(try seen(ids[0]) == ["First", "Late answer"], "the question waited for it")
    }

    @Test func aMessageNeedsAnOpenChannelAndIsCounted() async throws {
        let rig = try await AgentRig()
        let ids = try bots(3, in: rig)
        let channel = try rig.store.createChannel(draft([ids[0], ids[1]]), now: rig.now)
        #expect(throws: ChannelStoreError.messageEmpty) { try rig.store.addRequest(" \n", in: channel.id) }
        #expect(throws: ChannelStoreError.notMember) { try rig.store.addRequest("Hi", in: channel.id, to: ids[2]) }
        #expect(throws: ChannelStoreError.notFound) { try rig.store.addRequest("Hi", in: "gone") }
        try rig.store.pauseChannel(channel.id, now: rig.now)
        #expect(throws: ChannelStoreError.paused) { try rig.store.addRequest("Hi", in: channel.id) }
        try rig.store.resumeChannel(channel.id, now: rig.now)
        channel.setup.requestsPerDay = 2
        let named = try rig.store.addRequest("Hi", in: channel.id, to: ids[1], now: rig.now)
        #expect(named.hasPlan && named.addresseeID == ids[1])
        #expect(rig.store.channelThread(channel.id)?.messages.first?.addresseeID == ids[1])
        _ = try rig.store.addRequest("Again", in: channel.id, now: rig.now)
        #expect(throws: ChannelStoreError.dailyLimit(2)) { try rig.store.addRequest("More", in: channel.id, now: rig.now) }
        _ = try rig.store.addRequest("Tomorrow", in: channel.id, now: rig.now + 90_000)
        #expect(rig.store.requests(in: channel.id).count == 3)
    }

    @Test func aDeletedBotLeavesAndAChannelWithoutItsLeadPauses() async throws {
        let rig = try await AgentRig()
        let ids = try bots(3, in: rig)
        let channel = try rig.store.createChannel(draft(ids), now: rig.now)
        try rig.store.delete(ids[2])
        #expect(channel.status == .active && Set(channel.memberIDs) == [ids[0], ids[1]])
        try rig.store.delete(ids[0])
        #expect(channel.status == .paused && channel.memberIDs == [ids[1]])
        #expect(throws: ChannelStoreError.leadMissing) { try rig.store.resumeChannel(channel.id) }
    }

    @Test func aBotPausedElsewhereStopsItsTasks() async throws {
        let rig = try await AgentRig(server: AgentServerDouble())
        let agent = try rig.makeAgent()
        await rig.store.sync()
        let work = ThreadRecord(title: "Work"), own = ThreadRecord(title: "Bot")
        (work.taskID, work.agentID, own.agentID) = ("t", agent.id, agent.id)
        let task = MessageRecord(role: .assistant, content: ""), chat = MessageRecord(role: .assistant, content: "")
        for (thread, reply) in [(work, task), (own, chat)] {
            rig.context.insert(thread)
            rig.context.insert(reply)
            reply.thread = thread
        }
        let stopped = Counter()
        for reply in [task, chat] { LiveReplies.shared.begin(reply.id) { _ = stopped.next() } }
        defer { for reply in [task, chat] { LiveReplies.shared.end(reply.id) } }
        await rig.store.sync()
        agent.status = .paused
        await rig.store.sync()
        #expect(stopped.next() == 2, "only the task, and only once it is paused")
    }

    @Test func aDeletedChannelTakesItsMessagesAndWorkWithIt() async throws {
        let rig = try await AgentRig()
        let ids = try bots(2, in: rig)
        let channel = try rig.store.createChannel(draft(ids), now: rig.now)
        let other = try rig.store.createChannel(draft(ids), now: rig.now)
        for id in [channel.id, other.id] {
            let request = try rig.store.addRequest("Hi", in: id, now: rig.now)
            let task = ChannelTaskRecord(id: "task-\(id)", requestID: request.id, kind: .part, position: 0, ownerID: ids[0])
            rig.context.insert(task)
            let work = ThreadRecord(title: "Work")
            work.taskID = task.id
            rig.context.insert(work)
            rig.context.insert(ChannelNoteRecord(channelID: id, text: "By train"))
        }
        try rig.store.deleteChannel(channel.id)
        #expect(rig.store.channels.map(\.id) == [other.id] && rig.store.agents.count == 2)
        #expect(rig.store.channelThread(channel.id) == nil && rig.store.chat(ofTask: "task-\(channel.id)") == nil)
        #expect(rig.store.channelThread(other.id) != nil && rig.store.chat(ofTask: "task-\(other.id)") != nil)
        #expect(try rig.context.fetch(FetchDescriptor<ChannelNoteRecord>()).map(\.channelID) == [other.id])
        #expect(try rig.context.fetch(FetchDescriptor<ChannelTaskRecord>()).count == 1)
        #expect(try rig.context.fetch(FetchDescriptor<ChannelRequestRecord>()).count == 1)
    }

    /// A chat of a channel in a list would open without the channel around it, and as a bot's own chat it would be written into.
    @Test func noListShowsTheChatsOfAChannel() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let plain = ThreadRecord(title: "Plain"), channels = ThreadRecord(title: "Channel"), work = ThreadRecord(title: "Work")
        channels.channelID = "c"
        (work.taskID, work.agentID, work.modelID) = ("t", agent.id, "gguf/small")
        work.updatedAt = .distantFuture
        let all = [plain, channels, work]
        for thread in all {
            rig.context.insert(thread)
            let message = MessageRecord(role: .assistant, content: "Da Lat", modelID: "anyrouter/auto")
            rig.context.insert(message)
            message.thread = thread
        }
        #expect(ThreadListLogic.sections(from: all).recent.map(\.title) == ["Plain"])
        #expect(ThreadSearchLogic.results(in: all, query: "").map(\.thread.title) == ["Plain"])
        #expect(ThreadSearchLogic.results(in: all, query: "da lat").map(\.thread.title) == ["Plain"])
        let current = ThreadRecord(title: "Now"), reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(current)
        rig.context.insert(reply)
        let tools = ChatMemoryTools(context: rig.context, thread: current, reply: reply, settings: rig.settings)
        let found = try tools.searchChats(.object(["query": .string("Da Lat")]))
        #expect(found.contains("Plain") && !found.contains("Channel") && !found.contains("Work"))
        for thread in all { thread.isArchived = true }
        #expect(ThreadListLogic.archived(from: all).map(\.title) == ["Plain"])

        work.isArchived = false
        let own = try rig.store.openThread(for: agent.id)
        #expect(own != work.id)
        var changed = AgentDraft(agent)
        changed.modelRef = "anyrouter/auto"
        try rig.store.update(agent.id, with: changed)
        #expect(work.modelID == "gguf/small" && rig.store.thread(own)?.modelID == "anyrouter/auto")
    }

    @Test func aRunOfAChannelStaysHereAndDoesNotAskForTheBotsChat() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let run = AgentInstanceRun(agentID: agent.id, trigger: .message, now: rig.now)
        (run.channelRequestID, run.isDirty, run.messageID, run.status) = ("r", false, UUID(), .waitingApproval)
        rig.context.insert(run)
        rig.store.settleRuns(now: rig.now)
        #expect(run.status == .cancelled && !run.isDirty, "its reply is gone")
        run.status = .waitingApproval
        try rig.store.addMemory("Likes tea", for: agent.id)
        #expect(rig.store.waitingAgentIDs.isEmpty && rig.store.agentsWaitingHere.isEmpty)
        try AgentParts.forgetParts(of: agent, in: rig.context)
        #expect(!run.isDirty, "AnyRouter would show a run without its words")
        #expect(rig.store.runs(for: agent.id).map(\.id) == [run.id], "the bot's page shows it")
    }
}
