import Foundation

enum PromptSection: String, CaseIterable, Sendable {
    case base, instructions, profile, skills, summary, turns
}

struct PromptBudget: Equatable, Sendable {
    var profile: Int
    var memoryHits: Int
    var skills: Int = 0
    var skillSteps: Int = 0

    static func forModel(_ model: ModelDescriptor) -> PromptBudget {
        switch model.source {
        // Apple on Private Cloud Compute reads more (its contextSize, 32K) than the on-device model: the larger budget.
        case .apple, .gguf, .mlx:
            (model.contextLength ?? 0) > 4096
                ? PromptBudget(profile: 200, memoryHits: 300, skillSteps: 400) : PromptBudget(profile: 120, memoryHits: 150, skillSteps: 250)
        case .anyrouter: PromptBudget(profile: 500, memoryHits: 1500, skills: 1500)
        }
    }
}

struct AssembledPrompt: Equatable, Sendable {
    var systemPrompt: String
    var messages: [ModelMessage]
    var used: [PromptSection: Int]

    var total: Int { used.values.reduce(0, +) }
}

enum PromptAssembler {
    static let summaryHeading = "Earlier in this conversation (older messages were shortened into this summary):"
    static let perMessageTokens = 4

    static func assemble(
        instructions: String?, profile: String?, skills: String? = nil, summary: String?, turns: [ModelMessage]
    ) -> AssembledPrompt {
        let system = [AppPrompt.text, instructions, profile, skills].compactMap { $0 }.joined(separator: "\n\n")
        let summaryText = summary.map { summaryHeading + "\n" + $0 }
        var messages = turns
        if let summaryText, let first = messages.firstIndex(where: { $0.role == .user }) {
            messages[first].content = summaryText + "\n\n" + messages[first].content
        }
        let used: [PromptSection: Int] = [
            .base: TokenCountLogic.estimate(AppPrompt.text),
            .instructions: tokens(instructions),
            .profile: tokens(profile),
            .skills: tokens(skills),
            .summary: tokens(summaryText),
            .turns: turns.reduce(0) { $0 + TokenCountLogic.estimate($1) + perMessageTokens },
        ]
        return AssembledPrompt(systemPrompt: system, messages: messages, used: used)
    }

    static func injectedContext(_ parts: String?...) -> String? {
        let present = parts.compactMap { $0 }
        return present.isEmpty ? nil : present.joined(separator: "\n\n")
    }

    static func sent(_ message: ModelMessage, context: String?) -> ModelMessage {
        guard let context else { return message }
        var copy = message
        copy.content = context + "\n\n" + message.content
        return copy
    }

    /// The stored context of each question that this model may read again, by message id. A question's context goes only
    /// to the model that answered it: what a device model was given (device-only memories, a device skill) must not reach a
    /// cloud model after a switch, and a switch starts every cache over anyway. `keeps` is asked about that reply too: its
    /// recalled memories must still be allowed (agent design E8). A question with no reply yet keeps its own.
    /// `records` are in the order they were written.
    static func replayed(_ records: [MessageRecord], for modelID: String, keeping keeps: (MessageRecord) -> Bool) -> [UUID: String] {
        var contexts: [UUID: String] = [:]
        for (index, record) in records.enumerated() {
            guard record.role == .user, let context = record.injectedContext else { continue }
            guard let answer = records.dropFirst(index + 1).first, answer.role == .assistant else { contexts[record.id] = context; continue }
            if answer.modelID == modelID, keeps(answer) { contexts[record.id] = context }
        }
        return contexts
    }

    private static func tokens(_ text: String?) -> Int {
        text.map(TokenCountLogic.estimate) ?? 0
    }
}
