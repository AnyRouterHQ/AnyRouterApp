import Foundation
import SwiftData

/// What the screens of channels read from the store beyond its records.
extension AgentStore {
    /// The bots that are still there, the lead first.
    func members(of channelID: String) -> [ChannelMentionLogic.Bot] {
        (channel(channelID)?.memberIDs ?? []).compactMap(agent).map { ChannelMentionLogic.Bot(id: $0.id, name: $0.name) }
    }

    /// The bot answers with a cloud model.
    func isInCloud(_ id: String) -> Bool { agent(id)?.modelRef.flatMap(AgentRunnerLogic.source) == .anyrouter }

    /// `isAgreed`: the user lets the app send messages to cloud models at all.
    func notice(for channel: ChannelRecord, isAgreed: Bool) -> ChannelNotice? {
        let members = members(of: channel.id), setup = channel.setup.members
        return ChannelNotice.make(
            isPaused: channel.status == .paused, leadID: channel.leadID, members: members,
            unagreed: members.filter { isInCloud($0.id) && !(isAgreed && setup[$0.id]?.allowsCloud == true) })
    }

    // MARK: - List

    func row(for channel: ChannelRecord) -> AgentListLogic.Row {
        let facts = facts(of: channel)
        return AgentListLogic.Row(
            id: channel.id, name: channel.name, status: ChannelListLogic.status(facts), line: ChannelListLogic.line(facts),
            date: lastMessage(in: channel.id)?.createdAt ?? channel.createdAt)
    }

    func facts(of channel: ChannelRecord) -> ChannelListLogic.Facts {
        let request = nextRequest(in: channel.id) ?? requests(in: channel.id).last
        let last = lastMessage(in: channel.id)
        let working = request.flatMap { tasks(of: $0.id).first { $0.state == .running || $0.state == .waitingApproval } }
        return ChannelListLogic.Facts(
            isPaused: channel.status == .paused, request: request?.status,
            worker: botName(working?.ownerID ?? request?.addresseeID ?? channel.leadID), lastText: last?.plainContent,
            lastAuthor: last.flatMap { $0.role == .user ? nil : author(of: $0) }, topic: channel.topic,
            bots: members(of: channel.id).count)
    }

    private func lastMessage(in id: String) -> MessageRecord? {
        channelThread(id)?.messages.max { $0.createdAt < $1.createdAt }
    }

    /// Bots and channels that wait for an answer, for the badge of Bots.
    var waitingCountWithChannels: Int {
        waitingCount + channels.count(where: { nextRequest(in: $0.id)?.status == .waitingApproval })
    }

    // MARK: - Messages

    /// Who wrote an answer. Without an author it holds what several bots found.
    func author(of answer: MessageRecord) -> String { answer.authorID.map(botName) ?? "Several bots" }

    /// The request that `message` asks for, or answers.
    func request(of message: MessageRecord) -> ChannelRequestRecord? {
        let question = message.id, answer: UUID? = message.id
        return fetch(
            #Predicate<ChannelRequestRecord> { $0.questionID == question || $0.answerID == answer }, by: SortDescriptor(\.createdAt)
        ).first
    }

    func card(for request: ChannelRequestRecord) -> ChannelPlanCardLogic {
        let channel = self.channel(request.channelID)
        return ChannelPlanCardLogic(
            request: request, tasks: tasks(of: request.id), leadID: channel?.leadID ?? "",
            moneyLimitUSD: channel?.setup.moneyLimitUSD ?? ChannelConfig().moneyLimitUSD, isPaused: channel?.status != .active,
            name: { self.botName($0) }, reason: { task in task.runID.flatMap(self.run)?.failure.map(ChannelPlanCardLogic.reason) })
    }

    // MARK: - Changes

    /// Changes who is in a channel, or what a bot may do there.
    func editChannel(_ id: String, now: Date = Date(), _ edit: (inout ChannelDraft) -> Void) throws {
        guard let channel = channel(id) else { throw ChannelStoreError.notFound }
        var draft = ChannelDraft(channel)
        edit(&draft)
        try updateChannel(id, with: draft, now: now)
    }

    func setDailyLimit(_ requests: Int, of id: String, now: Date = Date()) throws {
        let channel = try ownedChannel(id)
        try change { _ in
            channel.setup.requestsPerDay = requests
            channel.updatedAt = now
        }
    }

    /// What the requests of the calendar month cost, in dollars.
    func costThisMonth(of id: String, now: Date = Date(), calendar: Calendar = .current) -> Double {
        requests(in: id).filter { calendar.isDate($0.createdAt, equalTo: now, toGranularity: .month) }.reduce(0) { $0 + $1.costUSD }
    }
}
