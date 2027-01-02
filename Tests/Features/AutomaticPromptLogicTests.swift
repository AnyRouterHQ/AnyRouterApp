import Foundation
import SwiftData
import Testing
@testable import AnyRouter

struct AutomaticPromptLogicTests {
    private func title(_ content: String, _ authorship: MessageAuthorship?, isBotChat: Bool = true) -> String? {
        AutomaticPromptLogic.title(of: content, authorship: authorship, isBotChat: isBotChat)
    }

    @Test func theAppsOwnPromptsAreOneQuietLine() {
        #expect(title(BotIdeaLogic.schedulePrompt, nil) == "Scheduled run")
        #expect(title(AgentRunnerLogic.manualPrompt, .automatic) == "Run started")
        #expect(title(AgentTaskLogic.continuePrompt, .automatic, isBotChat: false) == "Continued")
    }

    @Test func aScheduleWithWordsOfItsOwnSaysWhichOneRan() {
        #expect(title("Check the news\nfor AI", .automatic) == "Scheduled run: Check the news for AI")
        #expect(title(String(repeating: "x", count: 4_000), .automatic)?.count == 15 + AutomaticPromptLogic.promptLength)
    }

    @Test func whatSomeoneSentStaysAMessage() {
        #expect(title(BotIdeaLogic.schedulePrompt, .typed) == nil)
        #expect(title("Check the news", nil) == nil && title("Check the news", .mixed) == nil)
        #expect(title("Book the flights", .automatic, isBotChat: false) == nil, "the order of a task")
    }

    @MainActor @Test func aRunIsNotTheUsersWordsInTheListAndInASharedChat() throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let thread = ThreadRecord(title: "News")
        context.insert(thread)
        thread.agentID = "news"
        let run = MessageRecord(role: .user, content: "Check the news")
        context.insert(run)
        run.thread = thread
        run.authorship = .automatic
        #expect(ThreadRowLogic.summary(of: thread).preview == "Scheduled run: Check the news")
        #expect(ThreadShareText.text(for: thread) == "# News\n\nScheduled run: Check the news\n")
        thread.agentTaskID = "task"
        #expect(run.automaticTitle == nil, "the order of a task")
    }
}
