import Foundation

enum AgentPromptLogic {
    /// How a bot talks. Short, because the model on the device reads it with every message, and in front of the user's own
    /// instructions, which come last and win. It names no card: only cloud models learn how to write one (`RichGuide`).
    static let manner = """
        Talk like a good colleague in a chat. Start with the result, in a few short sentences, and say more only when asked. \
        Put what you read into your own words: never paste a page, its field names or empty values such as "(none)", and leave out what is missing. \
        Use this chat, your goal, your notes and your schedules, and do not ask for what they already say. \
        When the next step is clear, take it without being asked. When it is the user's decision, ask one short question with 2 to 5 options.
        """

    static let schedulesHeading = "Your schedules, which start by themselves:"
    static let schedulesShown = 5
    static let schedulePromptLength = 120

    /// When and what the bot does by itself, as data in front of the question. The words change only with a schedule, so a chat that
    /// has them already does not get them again.
    static func schedules(_ all: [(String, String)]) -> String? {
        guard !all.isEmpty else { return nil }
        let lines = all.prefix(schedulesShown).map { AgentMemoryLogic.line("\($0.0): \($0.1.prefix(schedulePromptLength))") }
        return ([schedulesHeading] + lines).joined(separator: "\n")
    }

    /// The instructions of an agent's chat: who it is, the goal that outlasts one conversation, and how the user wants it to
    /// work. Memory is not part of it, because memory reaches a model as data.
    /// `talks` is false for a task of a channel, whose result another bot reads and whose room is small.
    static func instructions(name: String, setup: AgentConfig, talks: Bool = true) -> String {
        let goal = setup.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = setup.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = ["You are \(name), a bot that works for the user over many conversations."]
        if talks { parts.append(manner) }
        if !goal.isEmpty { parts.append("Your goal, which every reply should serve:\n" + goal) }
        if !instructions.isEmpty { parts.append("How to work:\n" + instructions) }
        return parts.joined(separator: "\n\n")
    }
}
