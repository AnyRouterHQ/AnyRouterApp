import Foundation

/// A scheduled run says that there is nothing to tell. The call is the signal, so no words of the reply are read for it
/// (`AgentRunOutcomeLogic`).
struct NothingNewTool: BuiltInTool {
    let name = AgentRunOutcomeLogic.nothingNewName
    let title = "Nothing new"
    let summary = "End a scheduled run quietly"
    let description = "Call this on its own, after all other work, when this scheduled run found nothing new that needs the user: no notification is sent. "
        + "Not when something failed, or when you ask or report something."
    let schema: JSONSchema = #"{"type":"object","properties":{}}"#

    func run(_ arguments: JSONValue) async throws -> String { "The user gets no notification. End with one short sentence." }
}
