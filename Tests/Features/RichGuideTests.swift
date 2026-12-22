import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// What models are told of cards, and how a card reads where only text goes.
struct RichGuideTests {
    private let card = "Here:\n\n```card\n{\"kind\":\"figures\",\"items\":[{\"value\":\"€412\",\"label\":\"for two\"}]}\n```"

    @Test func theGuideNamesEveryKindAndItsExampleIsACard() {
        for kind in RichCard.Kind.allCases { #expect(RichGuide.text.contains(kind.rawValue), "\(kind)") }
        #expect(RichBlocks.split(RichGuide.text).filter(RichBlocks.isCard).map { RichBlocks.read($0, isLive: false) } == [
            .card(RichCard(title: "Pack", content: .checklist([RichCard.Check(text: "Passport"), RichCard.Check(text: "Charger")])), isWhole: true),
        ])
        #expect(TokenCountLogic.estimate(RichGuide.text) <= RichGuide.maxTokens)
    }

    @Test func onlyACloudModelIsToldAndTheStartOfItsPromptStays() {
        #expect(RichGuide.adding(to: "S", for: .anyrouter) == "S\n\n" + RichGuide.text)
        #expect(RichGuide.adding(to: nil, for: .anyrouter) == RichGuide.text)
        for source in [ModelSource.apple, .gguf, .mlx] {
            #expect(RichGuide.adding(to: "S", for: source) == "S")
            #expect(RichGuide.adding(to: nil, for: source) == nil)
        }
    }

    @Test func aLaterRequestReadsACardAsItsWords() {
        var reply = ModelMessage(role: .assistant, content: card)
        reply.written = "raw"
        let question = ModelMessage(role: .user, content: card)
        let sent = ReplyStreamLogic.prompt(
            turns: [question, reply], excluding: UUID(), compaction: nil, instructions: nil, profile: nil, skills: nil).messages
        #expect(sent.map(\.content) == [card, "Here:\n\n€412 for two"], "what the user pasted stays")
        #expect(sent.last?.written == "raw", "the model on the device goes on from its own bytes")
    }

    @Test func aCallBesideACardIsSentAsItWas() {
        let call = ModelMessage.Part.toolCall(ToolCall(id: "1", name: "web_search", argumentsJSON: "{}"))
        let message = ModelMessage(role: .assistant, parts: [call, .text(card)]).withCardsAsText
        #expect(message.parts == [call, .text("Here:\n\n€412 for two")])
    }

    @Test @MainActor func theChatListAShareAndARunShowNoJSON() throws {
        let container = try ModelContainer.anyRouter(inMemory: true)
        let thread = ThreadRecord(title: "Trip")
        container.mainContext.insert(thread)
        let reply = MessageRecord(role: .assistant, content: card)
        container.mainContext.insert(reply)
        reply.thread = thread
        #expect(ThreadRowLogic.summary(of: thread).preview == "Here: €412 for two")
        #expect(ThreadShareText.text(for: thread) == "# Trip\n\nAssistant:\nHere:\n\n€412 for two\n")
        #expect(AgentRunOutcomeLogic.summary(of: card) == "Here:\n\n€412 for two")
        #expect(ThreadSearchLogic.results(in: [thread], query: "€412").map(\.snippet) == ["Here: €412 for two"])
        #expect(ThreadSearchLogic.results(in: [thread], query: "figures").isEmpty, "nobody saw that word")
    }

    @Test func aTitleAndASummaryAreWrittenFromTheWords() throws {
        let apple = testModel()
        let exchange = [ModelMessage(role: .user, content: "What does it cost?"), ModelMessage(role: .assistant, content: card)]
        let title = try #require(TitleLogic.plan(source: .firstMessage, messages: exchange, chat: apple, models: [apple], isOnline: true))
        let chat = exchange + exchange + exchange
        let summary = ChatSummaryLogic.action(
            messages: chat, compactionSummary: nil, summarizedAt: nil, changedAt: Date(), chat: apple, models: [apple], isOnline: true)
        guard case .ask(let plan) = summary else {
            Issue.record("the chat is long enough for a summary")
            return
        }
        let fold = try #require(CompactionLogic.plan(messages: chat, compaction: nil, window: nil, keepRecent: 0))
        for request in [title.messages, plan.messages, CompactionLogic.request(for: fold).messages] {
            let text = try #require(request.first?.content)
            #expect(text.contains("€412 for two") && !text.contains("figures"))
        }
    }
}
