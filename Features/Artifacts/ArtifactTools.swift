import Foundation

// Both tools are writes that run without asking, except in a task that the user did not start (`ArtifactStore.tools(asking:)`).
// A local artifact is app content, like the reply's own text: nothing leaves the device, the reply shows it on a card and the
// user can delete it. Publishing is the user's own button in the viewer.
// They stay `.write`, not a read, so a relaunch never runs a finished call again and saves a second copy
// (`AgentRunLogic.settled`), and the agent never batches them with reads.

struct CreateArtifactTool: BuiltInTool {
    let store: ArtifactStore
    let sideEffect = ToolSideEffect.write
    var undoesInsteadOfAsking = true
    let name = ArtifactToolLogic.createName
    let title = "Create artifact"
    let summary = "Make a page or document you open in the app"
    let description = ArtifactToolLogic.createDescription
    let schema = JSONSchema(parsing: ArtifactToolLogic.createSchema)

    func run(_ arguments: JSONValue) async throws -> String { try await store.create(arguments) }
}

struct UpdateArtifactTool: BuiltInTool {
    let store: ArtifactStore
    let sideEffect = ToolSideEffect.write
    var undoesInsteadOfAsking = true
    /// In a task, a change to an artifact of another chat still asks.
    var ownOnly = false
    let name = ArtifactToolLogic.updateName
    let title = "Update artifact"
    let summary = "Change an artifact made in the chat"
    let description = ArtifactToolLogic.updateDescription
    let schema = JSONSchema(parsing: ArtifactToolLogic.updateSchema)

    func approvalNote(for arguments: JSONValue) async throws -> String? {
        guard ownOnly else { return nil }
        return try await store.otherChatNote(for: arguments)
    }

    func run(_ arguments: JSONValue) async throws -> String { try await store.update(arguments) }
}
