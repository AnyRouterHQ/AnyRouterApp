import Foundation

/// What a reply did before its answer: the thought and the tool calls, shown as one line.
struct ReplyActivity: Equatable {
    var reasoning: ReasoningTrace?
    /// The thought is still coming in.
    var isThinking = false
    var steps: [ToolStep] = []

    var symbol: String { steps.isEmpty ? "clock" : "wrench.and.screwdriver" }

    /// What happens now wins: a call that runs or asks, then the thought. When all of it is over, both in one sentence.
    func heading(_ chain: ToolChain) -> String {
        if chain.status != nil { return chain.heading }
        guard let reasoning else { return chain.heading }
        let thought = ReasoningLogic.title(durationMs: reasoning.durationMs, isStreaming: isThinking)
        return isThinking || steps.isEmpty ? thought : "\(thought) · \(chain.heading)"
    }

    /// The newest line of the thought, while it is what the reply does.
    func liveThought(_ chain: ToolChain) -> String? {
        guard isThinking, chain.status == nil, let reasoning else { return nil }
        return ReasoningLogic.latestLine(reasoning.text)
    }
}

enum ReplyPart: Equatable, Identifiable {
    case activity(ReplyActivity)
    case subagent(Subagent)
    case text(String)
    case file(ChatAttachment)
    case image(ChatAttachment)

    var id: String {
        switch self {
        case .activity: "activity"
        case .subagent(let subagent): "subagent-\(subagent.id)"
        case .text: "text"
        case .file(let attachment): "file-\(attachment.id)"
        case .image(let attachment): "image-\(attachment.id)"
        }
    }
}

enum ReplyParts {
    static func make(
        reasoning: ReasoningTrace?, steps: [ToolStep], content: String, isStreaming: Bool, attachments: [ChatAttachment] = []
    ) -> [ReplyPart] {
        var parts: [ReplyPart] = []
        let plain = steps.filter { !SubagentLogic.isSubagent($0) && !AppControlTool.isOwn($0) }
        if reasoning != nil || !plain.isEmpty {
            let thinking = isStreaming && reasoning != nil && reasoning?.durationMs == nil
            parts.append(.activity(ReplyActivity(reasoning: reasoning, isThinking: thinking, steps: plain)))
        }
        parts += steps.compactMap(SubagentLogic.make).map { .subagent($0) }
        if !content.isEmpty { parts.append(.text(content)) }
        parts += attachments.map { $0.kind == .image ? .image($0) : .file($0) }
        return parts
    }
}
