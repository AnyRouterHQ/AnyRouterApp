import Foundation

// Create and update are writes that run without asking. A local artifact is app content, like the reply's own text: nothing leaves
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

/// `publish_artifact`: it sends the artifact to AnyRouter, so it asks every time. It publishes private, always; Unlisted
/// and Public are the viewer's Visibility menu.
struct PublishArtifactTool: BuiltInTool {
    let publisher: ArtifactPublisher
    let sideEffect = ToolSideEffect.external
    let name = ArtifactToolLogic.publishName
    let title = "Publish artifact"
    let summary = "Put an artifact on AnyRouter, private"
    let description = ArtifactToolLogic.publishDescription
    let schema = JSONSchema(parsing: ArtifactToolLogic.publishSchema)
    let needsNetwork = true
    let approvalNote: String? = "This puts the artifact on AnyRouter as a private page that only you can open."
    var sourceID: String { ToolSourceCatalog.anyRouter.id }

    func run(_ arguments: JSONValue) async throws -> String { try await publisher.publish(arguments: arguments) }
}
