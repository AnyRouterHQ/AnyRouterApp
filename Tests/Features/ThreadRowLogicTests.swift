import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct ThreadRowLogicTests {
    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer.anyRouter(inMemory: true))
    }

    private func thread(_ context: ModelContext, modelID: String? = nil, _ messages: [MessageRecord]) -> ThreadRecord {
        let t = ThreadRecord(title: "Chat", createdAt: Date(timeIntervalSince1970: 1_000), modelID: modelID)
        context.insert(t)
        for (index, message) in messages.enumerated() {
            message.createdAt = t.createdAt.addingTimeInterval(Double(index))
            context.insert(message)
            message.thread = t
        }
        return t
    }

    @Test func theRowShowsTheNewestReplyAndTheModelThatWroteIt() throws {
        let c = try makeContext()
        let t = thread(c, modelID: "apple/foundation", [
            MessageRecord(role: .user, content: "Hi"),
            MessageRecord(role: .assistant, content: "Old", modelName: "GPT-5", modelID: "anyrouter/openai/gpt-5"),
            MessageRecord(role: .user, content: "And now?"),
            MessageRecord(role: .assistant, content: "**Newest** reply", modelName: "Claude Sonnet 4.6",
                          modelID: "anyrouter/anthropic/claude-sonnet-4-6"),
            MessageRecord(role: .system, content: "not shown"),
        ])
        #expect(ThreadRowLogic.summary(of: t) == .init(
            preview: "Newest reply", modelID: "anyrouter/anthropic/claude-sonnet-4-6", modelName: "Claude Sonnet 4.6"))
    }

    @Test func aReplyThatFailedWithoutTextLeavesTheQuestionMarkedAsTheUsers() throws {
        let c = try makeContext()
        let t = thread(c, modelID: "apple/foundation", [
            MessageRecord(role: .user, content: "# of seats\n in the hall?"),
            MessageRecord(role: .assistant, content: ""),
        ])
        #expect(ThreadRowLogic.summary(of: t) == .init(preview: "You: # of seats in the hall?", modelID: "apple/foundation"))
    }

    @Test func aChatWithoutTextHasNoPreview() throws {
        let c = try makeContext()
        #expect(ThreadRowLogic.summary(of: thread(c, [])) == .init())
    }

    @Test func aReplyLosesItsMarkdownMarks() {
        let reply = "# Plan\n\n**Day 1:** see [Alfama](https://example.com)\n- `tram 28`\n---\n> Enjoy"
        #expect(ThreadRowLogic.plainLine(reply) == "Plan Day 1: see Alfama tram 28 Enjoy")
        #expect(ThreadRowLogic.plainLine("```swift\nlet a = 1\n```") == "let a = 1")
        #expect(ThreadRowLogic.plainLine("| A | B |\n|---|---|") == "| A | B |")
        #expect(ThreadRowLogic.plainLine("#swift is a tag") == "#swift is a tag")
    }

    @Test func aLongReplyIsCutWithoutReadingItAll() {
        let paragraph = String(repeating: "x", count: 100)
        let line = ThreadRowLogic.plainLine([paragraph, paragraph, "never read"].joined(separator: "\n"))
        #expect(line.count == ThreadRowLogic.previewLength)
        #expect(!line.contains("never"))
    }

    @Test func voiceOverReadsTheDateThenThePinThePreviewAndTheModel() {
        #expect(ThreadRowLogic.spokenDetails(date: "Yesterday", isPinned: true, preview: "Go is fast.", modelName: "GPT-5")
                == "Yesterday, Pinned, Go is fast., GPT-5")
        #expect(ThreadRowLogic.spokenDetails(date: "09:41", isPinned: false, preview: nil, modelName: nil) == "09:41")
    }

    @Test func aChatThatWaitsForAnAnswerSaysSoFirst() {
        #expect(ThreadRowLogic.line(needsYou: true, bot: nil, text: "You: Send the note") == "Needs you · You: Send the note")
        #expect(ThreadRowLogic.line(needsYou: true, bot: "Bot", text: nil) == "Needs you · Bot")
        #expect(ThreadRowLogic.spokenDetails(date: "09:41", isPinned: true, needsYou: true, preview: "You: Send the note", modelName: nil)
                == "Needs you, 09:41, Pinned, You: Send the note")
    }

    @Test func anAgentsChatNamesTheAgentOnce() {
        let badge = AgentBadge(name: "Morning news", icon: "newspaper")
        #expect(ThreadRowLogic.line(bot: "Bot", text: "Three stories") == "Bot · Three stories")
        #expect(ThreadRowLogic.line(bot: nil, text: "Three stories") == "Three stories")
        #expect(ThreadRowLogic.line(bot: nil, text: nil) == nil)
        #expect(ThreadRowLogic.botLabel(badge, title: "Morning news") == "Bot", "the title says the name already")
        #expect(ThreadRowLogic.botLabel(badge, title: "Tuesday") == "Bot Morning news")
        #expect(ThreadRowLogic.botLabel(nil, title: "Tuesday") == nil)
        #expect(ThreadRowLogic.spokenDetails(date: "09:41", isPinned: false, agent: "Bot", preview: "Hi", modelName: nil)
                == "09:41, Bot, Hi")
    }

    /// A streaming reply changes its text many times a second; the row follows once, when the reply ends.
    @Test func aSummaryIsKeptUntilTheChatIsUpdated() throws {
        let c = try makeContext()
        let reply = MessageRecord(role: .assistant, content: "First")
        let t = thread(c, [reply])
        let summaries = ThreadSummaries()
        #expect(summaries.summary(of: t).preview == "First")
        reply.content = "First and more"
        #expect(summaries.summary(of: t).preview == "First")
        t.updatedAt = t.updatedAt.addingTimeInterval(1)
        #expect(summaries.summary(of: t).preview == "First and more")
    }

    @Test func anEmptyChatShowsItsFirstMessageAtOnce() throws {
        let c = try makeContext()
        let question = MessageRecord(role: .user, content: "")
        let t = thread(c, [question])
        let summaries = ThreadSummaries()
        #expect(summaries.summary(of: t).preview == nil)
        question.content = "Hello"
        #expect(summaries.summary(of: t).preview == "You: Hello")
    }
}
