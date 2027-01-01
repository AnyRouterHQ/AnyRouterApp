import Testing
@testable import AnyRouter

struct AutomaticPromptLogicTests {
    @Test func theAppsOwnPromptsAreOneQuietLine() {
        #expect(AutomaticPromptLogic.title(of: BotIdeaLogic.schedulePrompt, authorship: nil) == "Scheduled run")
        #expect(AutomaticPromptLogic.title(of: AgentRunnerLogic.manualPrompt, authorship: nil) == "Run started")
    }

    @Test func whatTheUserWroteStaysAMessage() {
        #expect(AutomaticPromptLogic.title(of: BotIdeaLogic.schedulePrompt, authorship: .typed) == nil)
        #expect(AutomaticPromptLogic.title(of: "Check the news", authorship: nil) == nil)
    }
}
