import Foundation

// Both tools are writes that run without asking. A local artifact is app content, like the reply's own text: nothing leaves
// the device, the reply shows it on a card and the user can delete it. Publishing is a separate tool that asks every time.
// They stay `.write`, not a read, so a relaunch never runs a finished call again and saves a second copy
// (`AgentRunLogic.settled`), and the agent never batches them with reads.

/// `create_artifact`.
struct CreateArtifactTool: BuiltInTool {
    let store: ArtifactStore
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = ArtifactToolLogic.createName
    let title = "Create artifact"
    let summary = "Make a page or document you open in the app"
    let description = ArtifactToolLogic.createDescription
    let schema = JSONSchema(parsing: ArtifactToolLogic.createSchema)

    func run(_ arguments: JSONValue) async throws -> String { try await store.create(arguments) }
}

/// `update_artifact`.
struct UpdateArtifactTool: BuiltInTool {
    let store: ArtifactStore
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = ArtifactToolLogic.updateName
    let title = "Update artifact"
    let summary = "Change an artifact made in the chat"
    let description = ArtifactToolLogic.updateDescription
    let schema = JSONSchema(parsing: ArtifactToolLogic.updateSchema)

    func run(_ arguments: JSONValue) async throws -> String { try await store.update(arguments) }
}
