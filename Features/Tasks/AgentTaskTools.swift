import Foundation

/// The bot starts a task from its own chat. It runs without asking, as "Run Now" does: the reply shows a row for it with the task's
/// page behind, and in the task every call that has to ask still asks.
struct StartTaskTool: BuiltInTool {
    let store: AgentStore
    let agentID: String
    let replyID: UUID
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = AgentTaskLogic.startName
    let title = "Start task"
    let summary = "Do longer work on its own"
    let description = "Start a task for longer work, such as research or comparing. It goes on in a chat of its own and the user can keep "
        + "talking to you. Then say in one sentence that you started it. Do not do the same work here."
    let schema: JSONSchema = """
        {"type":"object","properties":{"title":{"type":"string","description":"A few words"},\
        "instructions":{"type":"string","description":"All that is needed to do the work, because this chat is not read there"}},\
        "required":["title","instructions"]}
        """

    func run(_ arguments: JSONValue) async throws -> String {
        guard let text = arguments["instructions"]?.string else { throw BuiltInToolError("Missing the \"instructions\" argument.") }
        return try await store.startTask(
            AgentTaskOrder(agentID: agentID, title: arguments["title"]?.string, text: text, startedByMessageID: replyID))
    }
}

/// The bot says how far its task is. It changes only the task's own row.
struct UpdateTaskTool: BuiltInTool {
    let store: AgentStore
    let taskID: String
    let replyID: UUID
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = AgentTaskLogic.updateName
    let title = "Update task"
    let summary = "Show how far a task is"
    let description = "Show the user how far this task is. Always send all steps, with done for the finished ones. "
        + "Add question when you need an answer, or review when the user should look at the result."
    let schema: JSONSchema = """
        {"type":"object","properties":{"steps":{"type":"array","items":{"type":"object","properties":{"title":{"type":"string"},\
        "done":{"type":"boolean"}},"required":["title"]}},"question":{"type":"string","description":"One question for the user"},\
        "review":{"type":"boolean"}}}
        """

    func run(_ arguments: JSONValue) async throws -> String {
        let update = try AgentTaskLogic.update(from: arguments)
        try await store.update(taskID, with: update, from: replyID)
        return update.flag == nil ? "Shown." : "Shown. End your reply now and wait for the user."
    }
}

extension AgentStore {
    /// For the bot: the answer of its tool, once the task has begun.
    func startTask(_ order: AgentTaskOrder) async throws -> String {
        guard let taskRunner else { throw AgentStoreError.cannotRunYet }
        if let replyID = order.startedByMessageID, agentTasks(startedBy: replyID).count >= AgentTaskLogic.startsPerReply {
            throw BuiltInToolError("\(AgentTaskLogic.startsPerReply) tasks have started already. Tell the user about them.")
        }
        let work = try await taskRunner.startTask(order)
        return "The task “\(work.task.title)” has started. The user sees it below your reply."
    }
}
