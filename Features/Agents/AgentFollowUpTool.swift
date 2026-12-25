import Foundation

/// The bot plans one time to come back to something. It runs without asking, because a run nobody watches could not ask:
/// the user sees the follow-up in the bot's schedules and can delete it, and `AgentStore.planFollowUp` keeps the limits.
struct PlanFollowUpTool: BuiltInTool {
    let store: AgentStore
    let agentID: String
    let replyID: UUID
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = AgentFollowUpLogic.name
    let title = "Plan follow-up"
    let summary = "Come back to something later"
    let description = "Plan one later run to follow up on something unfinished, such as an answer that is due. "
        + "The user sees it and can delete it. Put all that the run needs in what. Give in_minutes or at."
    let schema: JSONSchema = """
        {"type":"object","properties":{"what":{"type":"string","description":"What to do then"},\
        "in_minutes":{"type":"integer","description":"Minutes from now"},\
        "at":{"type":"string","description":"Local time, like 2026-01-31T09:00"}},"required":["what"]}
        """

    func run(_ arguments: JSONValue) async throws -> String {
        try await store.planFollowUp(arguments, for: agentID, from: replyID)
    }
}
