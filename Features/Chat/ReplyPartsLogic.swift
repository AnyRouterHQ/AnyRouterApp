import Foundation

/// One piece of an assistant turn, in the order it is drawn. Each case has one view (see PLAN.md, Reply parts).
enum ReplyPart: Equatable, Identifiable {
    case reasoning(ReasoningTrace, isStreaming: Bool)
    case toolStep([ToolStep])
    case subagent(Subagent)
    case text(String)
    /// An artifact the reply saved, by its local id.
    case artifact(UUID)
    case file(ChatAttachment)
    case image(ChatAttachment)

    var id: String {
        switch self {
        case .reasoning: "reasoning"
        case .toolStep: "tools"
        case .subagent(let subagent): "subagent-\(subagent.id)"
        case .text: "text"
        case .artifact(let id): "artifact-\(id)"
        case .file(let attachment): "file-\(attachment.id)"
        case .image(let attachment): "image-\(attachment.id)"
        }
    }
}

enum ReplyParts {
    /// The parts of one reply: what the model thought, the tools it used, the subagents it started, its answer, the artifacts
    /// it saved, then the files and photos it carries. A call that saved an artifact shows as its card, not on the tool line.
    /// Empty parts are left out.
    /// The model is still thinking while the reply streams and its reasoning has no end yet.
    static func make(
        reasoning: ReasoningTrace?, steps: [ToolStep], content: String, isStreaming: Bool, attachments: [ChatAttachment] = []
    ) -> [ReplyPart] {
        var parts: [ReplyPart] = []
        if let reasoning { parts.append(.reasoning(reasoning, isStreaming: isStreaming && reasoning.durationMs == nil)) }
        let plain = steps.filter { !SubagentLogic.isSubagent($0) && ArtifactCardLogic.artifactID(of: $0) == nil }
        if !plain.isEmpty { parts.append(.toolStep(plain)) }
        parts += steps.compactMap(SubagentLogic.make).map { .subagent($0) }
        if !content.isEmpty { parts.append(.text(content)) }
        parts += ArtifactCardLogic.cards(steps).map { .artifact($0) }
        parts += attachments.map { $0.kind == .image ? .image($0) : .file($0) }
        return parts
    }
}
