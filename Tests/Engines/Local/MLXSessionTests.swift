import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U14: when an MLX model goes on in the session it kept and when it starts a new one. The session itself needs
/// a GPU, so the rule is tested on the conversations that reach it.
struct MLXSessionTests {
    private let chat = UUID()
    private let model = "mlx/org/model-4bit"
    private var key: MLXSessionKey { MLXSessionKey(modelID: model, sessionID: chat) }

    private func message(_ role: ModelMessage.Role, _ text: String) -> ModelMessage {
        ModelMessage(role: role, content: text)
    }

    private func conversation(_ messages: [ModelMessage], system: String? = "Be brief.") throws -> MLXConversation {
        try MLXConversation.split(messages: messages, systemPrompt: system)
    }

    /// The record of a session that answered the first question of a chat.
    private func kept(_ messages: [ModelMessage], answer: String, system: String? = "Be brief.", key: MLXSessionKey? = nil) throws -> MLXSessionLedger {
        MLXSessionLedger(key: key ?? self.key, conversation: try conversation(messages, system: system), answer: answer)
    }

    private let first = ModelMessage(role: .user, content: "Name a fruit.")

    @Test func theNextTurnOfTheSameChatReusesTheSession() throws {
        let ledger = try kept([first], answer: "Apple.")
        let next = try conversation([first, message(.assistant, "Apple."), message(.user, "Name a color.")])
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: next) == .reuse)
        // The turn after that goes on from the record of the turn before.
        let second = MLXSessionLedger(key: key, conversation: next, answer: "Blue.")
        let third = try conversation([
            first, message(.assistant, "Apple."), message(.user, "Name a color."), message(.assistant, "Blue."), message(.user, "An animal."),
        ])
        #expect(MLXSessionPlan.make(kept: second, key: key, next: third) == .reuse)
    }

    @Test func anotherChatOrAnotherModelStartsFresh() throws {
        let ledger = try kept([first], answer: "Apple.")
        let next = try conversation([first, message(.assistant, "Apple."), message(.user, "Name a color.")])
        #expect(MLXSessionPlan.make(kept: ledger, key: MLXSessionKey(modelID: model, sessionID: UUID()), next: next) == .fresh)
        #expect(MLXSessionPlan.make(kept: ledger, key: MLXSessionKey(modelID: "mlx/org/other", sessionID: chat), next: next) == .fresh)
    }

    @Test func aRequestWithoutAChatAlwaysStartsFresh() throws {
        let ledger = try kept([first], answer: "Apple.")
        let next = try conversation([first, message(.assistant, "Apple."), message(.user, "Name a color.")])
        #expect(MLXSessionPlan.make(kept: ledger, key: nil, next: next) == .fresh)
    }

    @Test func withNothingKeptTheSessionIsNew() throws {
        // The weights went (unload, memory warning, another model), and the kept session went with them.
        let next = try conversation([first, message(.assistant, "Apple."), message(.user, "Name a color.")])
        #expect(MLXSessionPlan.make(kept: nil, key: key, next: next) == .fresh)
    }

    @Test func aChangedSystemTextStartsFresh() throws {
        let ledger = try kept([first], answer: "Apple.")
        let turns = [first, message(.assistant, "Apple."), message(.user, "Name a color.")]
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: try conversation(turns, system: "Be long.")) == .fresh)
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: try conversation(turns, system: nil)) == .fresh)
        // The tool text is part of the system text, so a tool that joins the list changes it too.
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: try conversation(turns, system: "Be brief.\n\n<tools>search</tools>")) == .fresh)
    }

    @Test func anEditedOrDeletedEarlierMessageStartsFresh() throws {
        let ledger = try kept([first, message(.assistant, "Apple."), message(.user, "Name a color.")], answer: "Blue.")
        let tail = [message(.assistant, "Blue."), message(.user, "An animal.")]
        let edited = try conversation([message(.user, "Name a vegetable."), message(.assistant, "Apple."), message(.user, "Name a color.")] + tail)
        let deleted = try conversation([first, message(.user, "Name a color.")] + tail)
        let reworded = try conversation([first, message(.assistant, "Pear."), message(.user, "Name a color.")] + tail)
        for next in [edited, deleted, reworded] {
            #expect(MLXSessionPlan.make(kept: ledger, key: key, next: next) == .fresh)
        }
    }

    @Test func aRegeneratedReplyStartsFresh() throws {
        // The reply is dropped and the same question is asked again: the session still holds the old answer.
        let ledger = try kept([first], answer: "Apple.")
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: try conversation([first])) == .fresh)
    }

    @Test func aCompactionStartsFresh() throws {
        let ledger = try kept([first, message(.assistant, "Apple."), message(.user, "Name a color.")], answer: "Blue.")
        let folded = try conversation(
            [message(.user, "Summary of the chat so far: fruit and color.\n\nAn animal."), message(.assistant, "Blue."), message(.user, "A tree.")])
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: folded) == .fresh)
    }

    @Test func twoNewMessagesAtOnceStartFresh() throws {
        let ledger = try kept([first], answer: "Apple.")
        let next = try conversation([first, message(.assistant, "Apple."), message(.user, "A"), message(.assistant, "B"), message(.user, "C")])
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: next) == .fresh, "the session takes one new message")
    }

    @Test func aToolRoundGoesOnInTheSessionWhenItsHistoryMatches() throws {
        // Round 1 asked the question and the model wrote a call; round 2 sends that text and the results as the new turn.
        let call = "<tool_call>{\"name\": \"clock\"}</tool_call>"
        let ledger = try kept([first], answer: call)
        let results = "<tool_response>noon</tool_response>"
        let round2 = try conversation([first, message(.assistant, call), message(.user, results)])
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: round2) == .reuse)
        #expect(round2.prompt == results)
        // A round whose earlier text was changed, as clearing an old result does, no longer matches.
        let cleared = try conversation([first, message(.assistant, "[Result cleared]"), message(.user, results)])
        #expect(MLXSessionPlan.make(kept: ledger, key: key, next: cleared) == .fresh)
    }
}
