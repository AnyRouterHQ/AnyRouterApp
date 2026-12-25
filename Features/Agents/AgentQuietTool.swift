import Foundation

/// A scheduled run says that there is nothing to tell. The call is the signal, so no words of the reply are read for it
/// (`AgentRunOutcomeLogic`).
struct NothingNewTool: BuiltInTool {
    let name = AgentRunOutcomeLogic.nothingNewName
    let title = "Nothing new"
    let summary = "End a scheduled run quietly"
    let description = "Call this after all other work when this scheduled run found nothing new and nothing needs the user, "
        + "and write nothing, before or after: no notification is sent. Never when something failed, or when you ask or report."
    let schema: JSONSchema = #"{"type":"object","properties":{}}"#

    func run(_ arguments: JSONValue) async throws -> String { "Write nothing more, unless there is something to tell after all." }
}
