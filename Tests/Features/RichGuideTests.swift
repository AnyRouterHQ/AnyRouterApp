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
    }
}
