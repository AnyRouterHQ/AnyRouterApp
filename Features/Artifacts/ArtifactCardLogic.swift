import Foundation

/// Reads the artifacts a reply made out of its `create_artifact` and `update_artifact` steps, as `SubagentLogic` reads a
/// subagent. Pure, so the card is tested without a model.
enum ArtifactCardLogic {
    /// The artifact a finished call saved, or nil: another tool, a call still running, or one that failed.
    static func artifactID(of step: ToolStep) -> UUID? {
        guard step.call.name == ArtifactToolLogic.createName || step.call.name == ArtifactToolLogic.updateName,
              let result = step.result, !result.isError, result.text.hasPrefix(ArtifactToolLogic.resultPrefix)
        else { return nil }
        return UUID(uuidString: String(result.text.dropFirst(ArtifactToolLogic.resultPrefix.count).prefix(36)))
    }

    /// One card per artifact, in the order the reply first saved it.
    static func cards(_ steps: [ToolStep]) -> [UUID] {
        var ids: [UUID] = []
        for id in steps.compactMap(artifactID(of:)) where !ids.contains(id) { ids.append(id) }
        return ids
    }

    /// The SF Symbol of a kind on the card and in the list.
    static func symbol(for kind: ArtifactKind) -> String {
        switch kind {
        case .page: "globe"
        case .markdown, .document: "doc.text"
        case .slides: "rectangle.on.rectangle"
        case .image: "photo"
        case .diagram: "flowchart"
        case .react, .code: "chevron.left.forwardslash.chevron.right"
        case .sheet: "tablecells"
        case .whiteboard: "rectangle.and.pencil.and.ellipsis"
        case .design: "square.on.square"
        case .motion: "film"
        }
    }
}
