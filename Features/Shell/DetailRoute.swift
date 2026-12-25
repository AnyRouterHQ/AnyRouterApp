/// The one element type of every stack that can stand in the split view's detail column. The column keeps one
/// navigation state while its stacks change places, and a second element type there stops the app
/// (`AnyNavigationPath.Error.comparisonTypeMismatch`), so a new stack or value link there takes this type too.
/// The models keep their own typed paths and map them at the stack.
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
