import Foundation

enum AgentPromptLogic {
    /// The instructions of an agent's chat: who it is, the goal that outlasts one conversation, and how the user wants it to
    /// work. Memory is not part of it, because memory reaches a model as data.
    static func instructions(name: String, setup: AgentConfig) -> String {
        let goal = setup.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = setup.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = ["You are \(name), an agent that works for the user over many conversations."]
        if !goal.isEmpty { parts.append("Your goal, which every reply should serve:\n" + goal) }
        if !instructions.isEmpty { parts.append("How to work:\n" + instructions) }
        return parts.joined(separator: "\n\n")
    }
}
