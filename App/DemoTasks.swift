import Foundation
import SwiftData

extension DemoData {
    /// One task that asks something, one that the closed app ended, and one that is done. Their runs are not here, because they
    /// would change the pages of the bots.
    @MainActor
    static func insertTasks(in context: ModelContext, at now: Date) {
        let lunch = demoTask("lunch", "Team lunch on Friday", "demo-agent-trip", 900, now, in: context)
        lunch.task.steps = steps("Find places near the office", "Check the menus", "Book a table", done: 2)
        say("Find a place for lunch on Friday, for eight people.", "I found three places that have a table for eight.", in: lunch, context)
        lunch.task.flag = .question
        lunch.task.question = "Does anyone need a menu without meat?"
        lunch.task.flaggedReplyID = lunch.thread.messages.first { $0.role == .assistant }?.id

        let packing = demoTask("packing", "Make a packing list", "demo-agent-trip", 5_400, now, in: context)
        packing.task.steps = steps("Check the weather in May", "Write the list", done: 1)
        say("Make a packing list for Lisbon in May.", "It is mild, with a little rain.", in: packing, context)
        let reply = packing.thread.messages.first { $0.role == .assistant }
        reply?.failure = ReplyFailure(kind: .interrupted, detail: "The app closed while this reply was written.")

        let visas = demoTask("visas", "Do we need visas for Lisbon?", "demo-agent-trip", 90_000, now, in: context)
        visas.task.steps = steps("Look up the rules", "Sum them up", done: 2)
        say("Do we need visas for Lisbon?", "No visa is needed for stays under 90 days.", in: visas, context)
    }

    private static func steps(_ titles: String..., done: Int) -> [AgentTaskStep] {
        titles.enumerated().map { AgentTaskStep(title: $0.element, isDone: $0.offset < done) }
    }

    @MainActor
    private static func demoTask(
        _ id: String, _ title: String, _ agentID: String, _ ago: Double, _ now: Date, in context: ModelContext
    ) -> (task: AgentTaskRecord, thread: ThreadRecord) {
        let date = now.addingTimeInterval(-ago)
        let task = AgentTaskRecord(id: "demo-task-" + id, agentID: agentID, title: title, now: date)
        let thread = ThreadRecord(title: title, createdAt: date, modelID: AppleFoundationEngine.modelID)
        (thread.agentID, thread.agentTaskID, thread.memoryOff) = (agentID, task.id, true)
        context.insert(task)
        context.insert(thread)
        return (task, thread)
    }

    @MainActor
    private static func say(
        _ question: String, _ answer: String, in work: (task: AgentTaskRecord, thread: ThreadRecord), _ context: ModelContext
    ) {
        for (index, text) in [question, answer].enumerated() {
            let message = MessageRecord(
                role: index == 0 ? .user : .assistant, content: text,
                createdAt: work.task.createdAt.addingTimeInterval(Double(index)))
            context.insert(message)
            message.thread = work.thread
        }
    }
}
