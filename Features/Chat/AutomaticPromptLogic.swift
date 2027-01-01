import Foundation

/// The words the app itself puts to a bot when a run starts. The chat shows them as one quiet line, not as a message
/// of the user (TestFlight #120).
enum AutomaticPromptLogic {
    static func title(of content: String, authorship: MessageAuthorship?) -> String? {
        guard authorship != .typed else { return nil }
        switch content {
        case BotIdeaLogic.schedulePrompt: return String(localized: "Scheduled run")
        case AgentRunnerLogic.manualPrompt: return String(localized: "Run started")
        default: return nil
        }
    }
}
