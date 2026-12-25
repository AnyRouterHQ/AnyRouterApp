import Foundation
import SwiftData

/// Whether a text that a model writes may repeat words that are neither the user's nor the app's, such as a page's or a
/// file's. Code tells it from what was read; no model is asked. What cannot be told counts as outside.
@MainActor
enum OutsideText {
    /// Their answers hold only the app's words and what the same reply gave them. A tool that is not here counts as outside.
    private static let ownTools: Set<String> = [
        "current_date_time", "calculator", "alarm_set", "alarm_cancel", "remember", "forget", NotesLogic.name, AgentTaskLogic.startName, AgentTaskLogic.updateName,
        AgentFollowUpLogic.name, AgentRunOutcomeLogic.nothingNewName,
        AppControlTool.change, AppControlTool.read, AppControlTool.bot, AppControlTool.open,
    ]

    static func isRead(by step: ToolStep) -> Bool {
        // A server of the user can call its tool "calculator".
        guard step.sourceID == ToolSourceCatalog.device.id else { return true }
        if step.call.name == MemoryToolLogic.memoryName {
            let action = JSONValue.parse(step.call.argumentsJSON)?["action"]?.string
            return action != "add" && action != "remove"
        }
        return !ownTools.contains(step.call.name)
    }

    /// A message of the user with an origin is a copy, or a choice whose words a model wrote.
    static func isRead(by message: MessageRecord) -> Bool {
        message.role == .user
            ? message.origin != nil || !message.attachments.isEmpty : message.toolSteps.contains { isRead(by: $0) }
    }

    /// For what a model writes from the chat as it is now.
    static func isRead(in thread: ThreadRecord) -> Bool {
        thread.messages.contains { isRead(by: $0) } || wasRead(in: thread)
    }

    /// For a card that asks about a call. The call has brought nothing yet, so it does not count.
    static func wasRead(in thread: ThreadRecord) -> Bool {
        let steps = thread.messages.flatMap(\.toolSteps).filter { $0.result != nil }
        return steps.contains { isRead(by: $0) } || thread.messages.contains { $0.role == .user && isRead(by: $0) }
            || thread.compactions.last?.mayHoldOutsideText == true || isInMemory(of: thread)
    }

    /// For what a model saves while it writes `reply`, or the user takes from it.
    static func isRead(before reply: MessageRecord) -> Bool {
        guard let thread = reply.thread else { return true }
        return isRead(in: thread)
    }

    /// For a summary of the messages in `plan`.
    static func isRead(by plan: CompactionPlan, of thread: ThreadRecord) -> Bool {
        let folded = Set(plan.messages.map(\.id))
        return plan.previousMayHoldOutsideText || isInMemory(of: thread)
            || thread.messages.contains { folded.contains($0.id) && isRead(by: $0) }
    }

    /// What is remembered goes in front of the questions, so its marks count for the chat. So does what the task of a channel
    /// was given.
    private static func isInMemory(of thread: ThreadRecord) -> Bool {
        guard let context = thread.modelContext else { return true }
        // The titles and steps of tasks, and the follow-ups that a bot planned, are a model's words, and it may have read a page
        // before it wrote them.
        let modelsNotes = [AgentTaskLogic.noteHeading, AgentPromptLogic.followUpsHeading]
        if thread.messages.contains(where: { message in modelsNotes.contains { message.injectedContext?.contains($0) == true } }) {
            return true
        }
        if let id = thread.agentID {
            var usesOwnMemory = true
            if let taskID = thread.taskID {
                let sameID = FetchDescriptor(predicate: #Predicate<ChannelTaskRecord> { $0.id == taskID })
                guard let task = try? context.fetch(sameID).first, !task.readOutside else { return true }
                usesOwnMemory = task.usesOwnMemory
            }
            let live = FetchDescriptor(predicate: #Predicate<AgentMemoryItem> { $0.deletedAt == nil })
            guard let items = try? context.fetch(live) else { return true }
            let read = items.filter { $0.scope == .user || usesOwnMemory && $0.agentID == id }
            if read.contains(where: { $0.mayHoldOutsideText }) { return true }
        }
        let read = thread.messages.flatMap(\.memoryHits).map(\.memoryID) + (thread.profileSnapshot ?? []).map(\.id)
        guard !read.isEmpty else { return false }
        let clean = Set(MemoryStore(context: context).items.filter { !$0.mayHoldOutsideText }.map(\.id))
        return !clean.isSuperset(of: read)
    }
}
