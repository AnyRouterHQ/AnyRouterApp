import Foundation

enum AgentPromptLogic {
    /// How a bot works and talks. Short, because the model on the device reads it with every message, and in front of the
    /// user's own instructions, which come last and win. It names no card: only cloud models learn how to write one
    /// (`RichGuide`). It names no tool either, because a chat may have none. What holds for every chat is in `AppPrompt`.
    static let manner = """
        Work as the user's personal assistant. Result first, in a few short sentences. \
        Take clear next steps unasked and finish what you started; say what is not done. \
        Ask before sending, publishing, deleting or spending money, unless the user just asked for it. \
        If only the user can decide, ask one short question with 2 to 5 options. \
        Never ask for what this chat, your goal, notes or schedules already say. \
        Put what you read in your own words; never paste a page, its field names or "(none)".
        """

    /// In front of the question of a run that a schedule started.
    static let scheduledRunNote = "This message is a scheduled run and the user is away. "
        + "Report only what is new since your last report, or what needs the user."
    /// After it, only where the run has the tool that it names.
    static let nothingNewNote = "If there is neither, call nothing_new and write nothing."

    static let schedulesHeading = "Your schedules, which start by themselves:"
    /// What the bot planned for itself. Its words are a model's, which may have read a page before it wrote them (`OutsideText`).
    static let followUpsHeading = "Follow-ups that you planned:"
    static let schedulesShown = 5
    static let schedulePromptLength = 120

    /// When and what the bot does by itself, as data in front of the question. The words change only with a schedule, so a chat that
    /// has them already does not get them again.
    static func schedules(_ all: [(String, String)], heading: String = AgentPromptLogic.schedulesHeading) -> String? {
        guard !all.isEmpty else { return nil }
        let lines = all.prefix(schedulesShown).map { AgentMemoryLogic.line("\($0.0): \($0.1.prefix(schedulePromptLength))") }
        return ([heading] + lines).joined(separator: "\n")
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
