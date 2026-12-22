import Foundation
import Testing
@testable import AnyRouter

struct ReplyStreamLogicTests {
    private let older = ModelMessage(role: .user, content: "Plan a trip")
    private let olderReply = ModelMessage(role: .assistant, content: "Where to?")
    private let question = ModelMessage(role: .user, content: "Hanoi in May")
    private let reply = ModelMessage(role: .assistant, content: "")

    @Test func theReplyBeingWrittenIsNotSentAndTheSummaryLeadsTheFirstKeptQuestion() {
        let compaction = Compaction(lastMessageID: olderReply.id, summary: "They plan a trip.", droppedCount: 2, createdAt: Date())
        let prompt = ReplyStreamLogic.prompt(
            turns: [older, olderReply, question, reply], excluding: reply.id, compaction: compaction,
            instructions: "Be brief.", profile: nil, skills: "S")
        #expect(prompt.messages.map(\.id) == [question.id], "folded turns and the empty reply stay out of the request")
        #expect(prompt.messages[0].content == PromptAssembler.summaryHeading + "\n> They plan a trip.\n\nHanoi in May")
        #expect(prompt.systemPrompt == AppPrompt.text + "\n\nBe brief.\n\nS")
    }

    @Test func withoutACompactionEveryEarlierTurnIsSentAsItIs() {
        let prompt = ReplyStreamLogic.prompt(
            turns: [older, olderReply, question, reply], excluding: reply.id, compaction: nil,
            instructions: nil, profile: nil, skills: nil)
        #expect(prompt.messages == [older, olderReply, question])
        #expect(prompt.systemPrompt == AppPrompt.text)
    }

    @Test func aCloudModelOrAChatWithoutAQuestionPicksNoTools() {
        #expect(ReplyStreamLogic.toolPick(source: .anyrouter, question: "Weather?", picksAgain: true, routed: ["weather"], kept: []) == nil)
        #expect(ReplyStreamLogic.toolPick(source: .apple, question: nil, picksAgain: true, routed: ["weather"], kept: []) == nil)
    }

    @Test func aDeviceChatPicksByTheRouterThenByTheQuestionThenKeepsItsPick() {
        #expect(ReplyStreamLogic.toolPick(source: .gguf, question: "Weather?", picksAgain: true, routed: ["weather"], kept: ["date"])
                == ToolPick.kept(["weather"]), "the router's pick wins when the chat picks again")
        #expect(ReplyStreamLogic.toolPick(source: .apple, question: "Weather?", picksAgain: true, routed: nil, kept: ["date"])
                == ToolPick.fresh(question: "Weather?"))
        #expect(ReplyStreamLogic.toolPick(source: .mlx, question: "Weather?", picksAgain: false, routed: ["weather"], kept: ["date"])
                == ToolPick.kept(["date"]), "a chat that picked already keeps its pick until it compacts")
    }
}
