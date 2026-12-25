import Foundation

/// What a reply did before its answer: the thought and the tool calls, shown as one line.
struct ReplyActivity: Equatable {
    var reasoning: ReasoningTrace?
    /// The thought is still coming in.
    var isThinking = false
    var steps: [ToolStep] = []
    /// The reply is being written and has no word of its answer yet.
    var isLive = false
    /// How long its tools ran, known once the reply is over.
    var toolMs: Int?

    var symbol: String { steps.isEmpty ? "clock" : "wrench.and.screwdriver" }

    /// The model works and no call does: it thinks, or it reads what a call brought back.
    var isGenerating: Bool { isThinking || isLive && !steps.isEmpty }

    /// One line. While work runs it says what happens now; after that what was done, with the time it took.
    func heading(_ chain: ToolChain) -> String {
        if chain.status != nil { return chain.heading }
        if isGenerating { return ReasoningLogic.title(durationMs: nil, isStreaming: true) }
        if steps.isEmpty, let reasoning { return ReasoningLogic.title(durationMs: reasoning.durationMs, isStreaming: false) }
        var spent = toolMs ?? 0
        spent += reasoning?.durationMs ?? 0
        return spent > 0 ? "\(chain.heading) · \(ReasoningLogic.duration(spent))" : chain.heading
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
        reasoning: ReasoningTrace?, steps: [ToolStep], content: String, isStreaming: Bool, attachments: [ChatAttachment] = [],
        toolMs: Int? = nil
    ) -> [ReplyPart] {
        var parts: [ReplyPart] = []
        let plain = steps.filter { !SubagentLogic.isSubagent($0) && !AppControlTool.isOwn($0) }
        if reasoning != nil || !plain.isEmpty {
            let thinking = isStreaming && reasoning != nil && reasoning?.durationMs == nil
            parts.append(.activity(ReplyActivity(
                reasoning: reasoning, isThinking: thinking, steps: plain, isLive: isStreaming && content.isEmpty, toolMs: toolMs)))
        }
        parts += steps.compactMap(SubagentLogic.make).map { .subagent($0) }
        if !content.isEmpty { parts.append(.text(content)) }
        parts += attachments.map { $0.kind == .image ? .image($0) : .file($0) }
        return parts
    }
}
