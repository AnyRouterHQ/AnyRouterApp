import Foundation

/// The words that start a turn when nobody wrote a message: a schedule, Run Now, Continue on a task. They are shown as
/// one quiet line, not as a message of the user (TestFlight #120).
enum AutomaticPromptLogic {
    static let promptLength = 160

    /// Nil for a message that someone sent. `isBotChat`: the bot's own chat, where only its runs ask by themselves. In the
    /// chat of a task the first such message is the order, which stays a message.
    static func title(of content: String, authorship: MessageAuthorship?, isBotChat: Bool) -> String? {
        guard authorship != .typed else { return nil }
        switch content {
        case BotIdeaLogic.schedulePrompt: return String(localized: "Scheduled run")
        case AgentRunnerLogic.manualPrompt: return String(localized: "Run started")
        case AgentTaskLogic.continuePrompt: return String(localized: "Continued")
        default: break
        }
        guard authorship == .automatic, isBotChat else { return nil }
        // A bot can have several schedules, so this says which one it was.
        let prompt = content.prefix(promptLength).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(localized: "Scheduled run: \(prompt)")
    }
}

extension MessageRecord {
    /// The quiet line that stands for this message. Nil for a message that someone sent.
    var automaticTitle: String? {
        guard role == .user, attachmentsData == nil else { return nil }
        return AutomaticPromptLogic.title(
            of: content, authorship: authorship, isBotChat: thread?.agentID != nil && thread?.isListed == true)
    }
}
