import Foundation

/// One line for a reply that used tools, sent with that reply's text on every later request (agent design 3.4), so
/// "read the second page again" works without replaying results. Derived from the stored steps the same way each time,
/// in fixed English without cost, whatever the app's language, so a turn's text never changes after it was first sent
/// (agent v2 U10).
enum ToolDigestLogic {
    static let maxCalls = 3

    static func digest(_ steps: [ToolStep]) -> String? {
        guard !steps.isEmpty else { return nil }
        var parts = steps.prefix(maxCalls).map { ToolRowLogic.title(for: $0, showsCost: false) }
        if steps.count > maxCalls { parts.append("and \(steps.count - maxCalls) more") }
        return "[Tools: " + parts.joined(separator: "; ") + "]"
    }

    /// The chat as a model reads it. A reply with the rounds its run sent goes back as those rounds (agent v2 U5b); any
    /// other reply that used tools ends with its digest.
    static func turns(_ messages: [ModelMessage], steps: [UUID: [ToolStep]], sent: [UUID: [AgentRound]] = [:]) -> [ModelMessage] {
        messages.map { message in
            if let rounds = sent[message.id], !rounds.isEmpty {
                return ModelMessage(id: message.id, replaying: rounds, attachments: message.attachments, createdAt: message.createdAt)
            }
            guard let line = steps[message.id].flatMap(digest) else { return message }
            var copy = message
            copy.content += "\n\n" + line
            return copy
        }
    }
}
