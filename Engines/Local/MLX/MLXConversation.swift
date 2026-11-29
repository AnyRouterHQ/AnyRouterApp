import Foundation

/// A chat split the way `ChatSession` wants it: system instructions, earlier turns, and the message to answer.
struct MLXConversation: Equatable, Sendable {
    var instructions: String?
    var history: [PromptMessage]
    var prompt: String

    static func split(messages: [ModelMessage], systemPrompt: String?) throws -> MLXConversation {
        let all = PromptBuilder.promptMessages(from: messages, systemPrompt: systemPrompt)
        let system = all.filter { $0.role == "system" }.map(\.content)
        let turns = all.filter { $0.role != "system" }
        guard let last = turns.last else { throw MLXError.emptyConversation }
        return MLXConversation(
            instructions: system.isEmpty ? nil : system.joined(separator: "\n\n"),
            history: Array(turns.dropLast()),
            prompt: last.content)
    }
}

/// Whose kept `ChatSession` it is (agent v2 U14): the model and the chat. One model is resident at a time, so the app
/// keeps one session, the most recent pair.
struct MLXSessionKey: Hashable, Sendable {
    var modelID: String
    var sessionID: UUID
}

/// What a kept session has read: the system text, then every message in order, ending with its own last answer.
struct MLXSessionLedger: Equatable, Sendable {
    let key: MLXSessionKey
    let instructions: String?
    let messages: [PromptMessage]

    /// The record after `conversation` was answered with `answer`, the text the session wrote.
    init(key: MLXSessionKey, conversation: MLXConversation, answer: String) {
        self.key = key
        instructions = conversation.instructions
        messages = conversation.history + [
            PromptMessage(role: "user", content: conversation.prompt), PromptMessage(role: "assistant", content: answer),
        ]
    }

    /// Whether `next` only adds its prompt to what the session has read. The history must match exactly, not as a
    /// prefix: an edited or deleted message, a compaction, cleared tool results and a regenerated reply (the old history
    /// without the reply) each change it, and the session would answer from a chat that no longer exists.
    func extends(_ next: MLXConversation) -> Bool {
        next.instructions == instructions && next.history == messages
    }
}

/// Whether a request goes on in the kept session or starts a new one.
enum MLXSessionPlan: Equatable, Sendable {
    case fresh
    /// Send only the request's prompt to the kept session.
    case reuse

    /// `key` is nil for a request outside a chat, which always starts fresh.
    static func make(kept: MLXSessionLedger?, key: MLXSessionKey?, next: MLXConversation) -> MLXSessionPlan {
        guard let kept, let key, kept.key == key, kept.extends(next) else { return .fresh }
        return .reuse
    }
}
