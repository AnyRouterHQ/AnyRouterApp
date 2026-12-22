import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// What the screens of a channel read from the store, and how its chat sends and stops.
@MainActor
struct ChannelScreensStoreTests {
    @MainActor
    private struct Room {
        let rig: AgentRig
        let runner: ChannelRunner
        let channel: ChannelRecord
        let lead: AgentInstanceRecord
        let helper: AgentInstanceRecord

        var store: AgentStore { rig.store }

        func chat() throws -> ChatViewModel {
            ChatViewModel(
                thread: try store.openChannelThread(for: channel.id), context: rig.context, registry: rig.registry, settings: rig.settings,
                models: rig.models, channel: ChannelChat(id: channel.id, store: store, runner: runner))
        }
    }

    private func makeRoom(_ steps: [AgentStepScript.Step] = [], cloudHelper: Bool = false) async throws -> Room {
        let rig = try await AgentRig(steps)
        let lead = try rig.makeAgent { $0.name = "Planner" }
        let helper = try rig.makeAgent {
            $0.name = "Scout"
            if cloudHelper { $0.modelRef = "anyrouter/auto" }
        }
        var draft = ChannelDraft()
        (draft.name, draft.topic, draft.leadID) = ("Trip", "Lisbon", lead.id)
        for bot in [lead, helper] { draft.members[bot.id] = ChannelMember(since: rig.now) }
        let channel = try rig.store.createChannel(draft, now: rig.now)
        return Room(rig: rig, runner: ChannelRunner(runner: rig.runner, approver: rig.approvals), channel: channel, lead: lead, helper: helper)
    }

    // MARK: - Chat

    @Test func theChatOfAChannelAsksItsBots() async throws {
        let room = try await makeRoom([.text("At 9")])
        let chat = try room.chat()
        #expect(chat.model == nil && !chat.canRegenerate)
        #expect(chat.channel?.mentionItems.map(\.title) == ["Planner", "Scout"], "the lead first")
        #expect(chat.channel?.mentionItems.map(\.detail) == ["Leads", ""])
        chat.input = "@Scout when does it leave?"
        #expect(chat.send() == nil)
        #expect(chat.input.isEmpty && chat.isStreaming && chat.errorMessage == nil)
        let request = try #require(room.store.requests(in: room.channel.id).first)
        #expect(request.addresseeID == room.helper.id, "a name that was typed out counts")
        #expect(room.store.message(request.questionID)?.content == "when does it leave?")
        room.rig.now += 60
        await room.runner.finishWork(in: room.channel.id)
        #expect(!chat.isStreaming && chat.messages.map(\.content) == ["when does it leave?", "At 9"])
        #expect(!chat.canRegenerate)
    }

    /// Words that a model wrote and the user only tapped must not count as the user's own.
    @Test func aTappedChoiceKeepsWhereItCameFrom() async throws {
        let room = try await makeRoom([.text("Yes")])
        let chat = try room.chat()
        let items = try #require(chat.channel?.mentionItems)
        chat.addMention(items[0])
        chat.addMention(items[1])
        #expect(chat.mentions.map(\.botID) == [room.helper.id], "one bot answers alone, so the second one replaces the first")
        chat.fillOffered("Book it")
        _ = chat.send()
        let request = try #require(room.store.requests(in: room.channel.id).first)
        #expect(request.addresseeID == room.helper.id && chat.mentions.isEmpty)
        #expect(room.store.message(request.questionID)?.origin == MessageRecord.choiceOrigin)
        await room.runner.finishWork(in: room.channel.id)
    }

    @Test func aMessageIsTakenWhileTheBotsWorkAndStopEndsBoth() async throws {
        let room = try await makeRoom([.hang([.text("Work")])])
        let chat = try room.chat()
        chat.input = "@Scout one"
        _ = chat.send()
        #expect(!chat.canQueue, "there is nothing to send")
        chat.input = "@Scout two"
        #expect(chat.canQueue)
        chat.enqueue()
        #expect(chat.input.isEmpty && room.store.requests(in: room.channel.id).count == 2)
        chat.stop()
        await room.runner.finishWork(in: room.channel.id)
        #expect(!chat.isStreaming && room.store.requests(in: room.channel.id).map(\.status) == [.cancelled, .cancelled])
    }

    @Test func aMessageThatCannotBeSentStays() async throws {
        let room = try await makeRoom()
        let chat = try room.chat()
        try room.store.pauseChannel(room.channel.id)
        chat.input = "Hello"
        _ = chat.send()
        #expect(chat.input == "Hello" && chat.errorMessage == ChannelStoreError.paused.localizedDescription)
        #expect(room.store.requests(in: room.channel.id).isEmpty)
    }

    @Test func aPausedBotCannotBeNamed() async throws {
        let room = try await makeRoom()
        try room.store.pause(room.helper.id)
        #expect(try room.chat().channel?.mentionItems.map(\.unavailableReason) == [nil, "Paused"])
    }

    // MARK: - List

    @Test func theRowOfAChannelFollowsItsWork() async throws {
        let room = try await makeRoom()
        let store = room.store
        #expect(store.row(for: room.channel).line == "Lisbon" && store.row(for: room.channel).date == room.rig.now)
        room.rig.now += 60
        let request = try store.addRequest("When?", in: room.channel.id, now: room.rig.now)
        #expect(store.row(for: room.channel).status == .running && store.row(for: room.channel).date == room.rig.now)
        #expect(store.waitingCountWithChannels == store.waitingCount)
        request.status = .waitingApproval
        #expect(store.row(for: room.channel).status == .waiting)
        #expect(store.waitingCountWithChannels == store.waitingCount + 1, "the badge counts it")
        store.cancelRequest(request, now: room.rig.now)
        #expect(store.row(for: room.channel).line == "You: When?")
        try store.pauseChannel(room.channel.id)
        #expect(store.row(for: room.channel).status == .paused)
    }

    // MARK: - Work

    @Test func bothMessagesOfARequestLeadToItsWork() async throws {
        let room = try await makeRoom([.text("B: find trains\ndone"), .text("At 9"), .text("Take the train at 9")])
        let request = try room.runner.ask("Plan it", in: room.channel.id)
        room.rig.now += 60
        await room.runner.finishWork(in: room.channel.id)
        let store = room.store
        let question = try #require(store.message(request.questionID)), answer = try #require(request.answerID.flatMap(store.message))
        #expect(store.request(of: question)?.id == request.id && store.request(of: answer)?.id == request.id)
        #expect(store.author(of: answer) == "Planner")
        #expect(store.card(for: request).summary == "Scout helped")
        #expect(store.card(for: request).card.rows.map(\.state) == ["Scout · Done", "Planner · Done"])
        let thread = try #require(store.channelThread(room.channel.id))
        let shared = ThreadShareText.text(for: thread) { store.author(of: $0) }
        #expect(shared.contains("Planner:\nTake the train at 9"), "a shared channel names the bot and not its model")
        answer.authorID = nil
        #expect(store.author(of: answer) == "Several bots")
        #expect(store.row(for: room.channel).line == "Several bots: Take the train at 9")
    }

    @Test func aBotThatHangsSaysSoOnTheCard() async throws {
        let room = try await makeRoom([.hang([.text("Work")])])
        let runner = ChannelRunner(runner: room.rig.runner, approver: room.rig.approvals, taskSeconds: 1)
        let request = try runner.ask("When?", in: room.channel.id, to: room.helper.id)
        await runner.finishWork(in: room.channel.id)
        #expect(room.store.card(for: request).card.rows.first?.state == "Scout stopped: it took more than 4 minutes")
    }

    // MARK: - What it needs

    @Test func aCloudBotWaitsForTheAgreement() async throws {
        let room = try await makeRoom(cloudHelper: true)
        let store = room.store, id = room.helper.id
        #expect(store.isInCloud(id) && !store.isInCloud(room.lead.id) && !store.isInCloud("gone"))
        #expect(store.notice(for: room.channel, isAgreed: true) == .needsAgreement(id: id, name: "Scout"))
        try store.editChannel(room.channel.id, now: room.rig.now) { $0.members[id]?.allowsCloud = true }
        #expect(store.notice(for: room.channel, isAgreed: true) == nil)
        #expect(store.notice(for: room.channel, isAgreed: false) == .needsAgreement(id: id, name: "Scout"), "the app itself may not send")
    }

    @Test func aChannelWhoseLeadWasDeletedAsksForANewOneAndGoesOn() async throws {
        let room = try await makeRoom([.text("At 9")])
        let store = room.store
        let third = try room.rig.makeAgent { $0.name = "Quill" }
        try store.editChannel(room.channel.id, now: room.rig.now) { $0.members[third.id] = ChannelMember(since: room.rig.now) }
        let request = try store.addRequest("When?", in: room.channel.id, to: room.helper.id, now: room.rig.now)
        try store.delete(room.lead.id)
        #expect(store.notice(for: room.channel, isAgreed: true) == .leadGone)
        #expect(store.card(for: request).card.title == "Paused")
        try store.editChannel(room.channel.id, now: room.rig.now) { $0.leadID = third.id }
        try store.resumeChannel(room.channel.id)
        room.runner.open(room.channel.id)
        await room.runner.finishWork(in: room.channel.id)
        #expect(request.status == .done && store.notice(for: room.channel, isAgreed: true) == nil)
    }

    // MARK: - Limits

    @Test func theLimitsOfAChannelCanBeChanged() async throws {
        let room = try await makeRoom()
        let store = room.store, id = room.channel.id
        try store.setDailyLimit(1, of: id, now: room.rig.now)
        _ = try store.addRequest("One", in: id, now: room.rig.now)
        #expect(throws: ChannelStoreError.dailyLimit(1)) { try store.addRequest("Two", in: id, now: room.rig.now) }
        try store.editChannel(id, now: room.rig.now) { $0.moneyLimitUSD = 0.5 }
        #expect(room.channel.setup.moneyLimitUSD == 0.5 && room.channel.setup.requestsPerDay == 1)
        #expect(throws: ChannelStoreError.notFound) { try store.editChannel("gone") { $0.name = "x" } }
    }

    @Test func theCostIsThatOfTheMonth() async throws {
        let room = try await makeRoom()
        let store = room.store, id = room.channel.id
        for (days, cost) in [(0.0, 0.02), (1, 0.03), (40, 1)] {
            let request = try store.addRequest("Hi", in: id, now: room.rig.now.addingTimeInterval(-86_400 * days))
            request.costUSD = cost
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(abs(store.costThisMonth(of: id, now: room.rig.now, calendar: calendar) - 0.05) < 0.000_1)
    }
}
