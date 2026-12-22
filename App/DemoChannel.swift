import Foundation
import SwiftData

extension DemoData {
    /// One channel with an answer that two bots worked on and one was left out of, and a request that ended with the app, so
    /// the chat shows the folded work and the plan. The work chats have no runs: a run would change the pages of the bots.
    @MainActor
    static func insertChannel(in context: ModelContext, at now: Date) {
        let (lead, helper, away) = ("demo-agent-trip", "demo-agent-news", "demo-agent-reading")
        let start = now.addingTimeInterval(-7_200)
        let channel = ChannelRecord(
            id: "demo-channel-trip", name: "Lisbon trip", topic: "Our week in Lisbon in May", leadID: lead, now: start)
        var setup = ChannelConfig()
        for (index, id) in [lead, helper, away].enumerated() {
            setup.members[id] = ChannelMember(since: start.addingTimeInterval(Double(index)))
        }
        channel.setup = setup
        context.insert(channel)
        let thread = ThreadRecord(title: channel.name, createdAt: start)
        (thread.channelID, thread.memoryOff) = (channel.id, true)
        context.insert(thread)

        func add(_ role: ModelMessage.Role, _ text: String, _ seconds: Double, to thread: ThreadRecord) -> MessageRecord {
            let message = MessageRecord(role: role, content: text, createdAt: start.addingTimeInterval(seconds))
            context.insert(message)
            message.thread = thread
            return message
        }
        func ask(_ text: String, _ seconds: Double, _ name: String) -> ChannelRequestRecord {
            let request = ChannelRequestRecord(
                id: "demo-request-" + name, channelID: channel.id, questionID: add(.user, text, seconds, to: thread).id,
                now: start.addingTimeInterval(seconds))
            request.hasPlan = true
            context.insert(request)
            return request
        }
        func work(_ kind: ChannelTaskKind, _ owner: String, _ part: String, _ result: String, for request: ChannelRequestRecord) {
            let task = ChannelTaskRecord(
                id: "\(request.id)-\(kind.rawValue)", requestID: request.id, kind: kind, position: kind == .part ? 0 : 1, ownerID: owner,
                askedByID: kind == .part ? lead : nil, instruction: part, modelRef: AppleFoundationEngine.modelID)
            (task.state, task.result, task.runID) = (.done, result, "demo-run-" + task.id)
            context.insert(task)
            let chat = ThreadRecord(title: channel.name, createdAt: request.createdAt, modelID: AppleFoundationEngine.modelID)
            (chat.agentID, chat.taskID, chat.memoryOff) = (owner, task.id, true)
            context.insert(chat)
            _ = add(.user, part, 60, to: chat)
            _ = add(.assistant, result, 70, to: chat)
        }

        let done = ask("Is anything closed in the week of May 11?", 120, "done")
        work(.part, helper, "Look for strikes and holidays in Lisbon from May 11 to 17.",
             "No holiday in that week. The trains strike on May 13.", for: done)
        let text = "Nothing is closed that week, but the trains strike on May 13. Go to Sintra on May 12 instead."
        work(.answer, lead, "", text, for: done)
        let answer = add(.assistant, text, 180, to: thread)
        answer.authorID = lead
        (done.status, done.answerID, done.endedAt, done.away) = (.done, answer.id, answer.createdAt, [away: .paused])
        (done.steps, done.workedSeconds) = (3, 48)

        let left = ask("What should we pack?", 5_400, "left")
        work(.part, helper, "Say what the weather is like in Lisbon in the middle of May.", "Sunny, 15 to 23 degrees, little rain.", for: left)
        left.status = .interrupted
        thread.updatedAt = left.createdAt
    }
}

extension DemoModel {
    /// What the lead of a channel answers when it has to share the work: a plan that every channel can follow. Nil for any
    /// other question.
    static func plan(for request: ModelRequest) -> String? {
        request.prompt.system == ChannelPromptLogic.planInstructions ? "B: Look up what we need to know\ndone" : nil
    }
}
