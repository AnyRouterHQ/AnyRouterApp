/// A page of the split view's detail column, which is one stack for the chat and every area (`ShellModel.detailPath`).
/// The sheets of the same areas and Make take it too, so a screen has the same links in both.
enum DetailRoute: Hashable, Sendable {
    case apps(AppsRoute)
    case bots(AgentRoute)
    case task(String)
    case artifact(ArtifactListItem)

    var appsRoute: AppsRoute? { if case .apps(let route) = self { route } else { nil } }
    var agentRoute: AgentRoute? { if case .bots(let route) = self { route } else { nil } }
    var taskID: String? { if case .task(let id) = self { id } else { nil } }
    var artifactItem: ArtifactListItem? { if case .artifact(let item) = self { item } else { nil } }
}
