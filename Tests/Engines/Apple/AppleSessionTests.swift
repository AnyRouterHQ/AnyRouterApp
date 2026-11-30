import XCTest

@testable import AnyRouter

/// Agent v2 U15: when an Apple chat goes on in the session it kept, and when it starts a new one.
final class AppleSessionTests: XCTestCase {
    private let chat = UUID()

    private func tool(_ name: String, description: String = "a tool") -> ToolSpec {
        ToolSpec(name: name, title: nil, description: description, schema: "{}", isReadOnly: true)
    }

    private func key(
        _ id: UUID? = nil, instructions: String? = "Be brief.", tools: [ToolSpec]? = nil
    ) -> AppleSessionKey {
        AppleSessionKey(sessionID: id ?? chat, instructions: instructions, tools: tools ?? [tool("calculator")])
    }

    private func turn(_ isUser: Bool, _ text: String) -> ApplePrompt.Turn { ApplePrompt.Turn(isUser: isUser, text: text) }

    /// The chat as the model reads it when `question` is the user's last message, after `history`.
    private func conversation(_ history: [ApplePrompt.Turn], _ question: String, instructions: String? = "Be brief.") -> ApplePrompt.Conversation {
        ApplePrompt.Conversation(instructions: instructions, history: history, question: question)
    }

    /// What a session holds after the first turn of a chat was answered "Four."
    private func keptAfterFirstTurn(key: AppleSessionKey? = nil) throws -> AppleSessionLedger {
        try XCTUnwrap(AppleSessionLedger(
            key: key ?? self.key(), after: conversation([], "2+2?"), answer: " Four.\n", completed: true, toolCalls: 0))
    }

    private var secondTurn: ApplePrompt.Conversation {
        conversation([turn(true, "2+2?"), turn(false, "Four.")], "And 3+3?")
    }

    // MARK: Key

    func testTheKeyChangesWithTheChatTheInstructionsAndTheTools() {
        let base = key()
        XCTAssertEqual(base, key())
        XCTAssertNotEqual(base, key(UUID()), "another chat")
        XCTAssertNotEqual(base, key(instructions: "Be brief. Use English."), "other instructions")
        XCTAssertNotEqual(base, key(instructions: nil), "no instructions")
        XCTAssertNotEqual(base, key(tools: [tool("calculator"), tool("current_date_time")]), "another tool")
        XCTAssertNotEqual(base, key(tools: []), "no tools")
        XCTAssertNotEqual(base, key(tools: [tool("calculator", description: "changed")]), "same name, another description")
    }

    func testTheOrderOfTheToolsDoesNotChangeTheKey() {
        XCTAssertEqual(
            key(tools: [tool("calculator"), tool("current_date_time")]),
            key(tools: [tool("current_date_time"), tool("calculator")]))
    }

    // MARK: Plan

    func testAnExactExtensionOfWhatTheSessionReadIsReused() throws {
        XCTAssertEqual(AppleSessionPlan.make(kept: try keptAfterFirstTurn(), key: key(), next: secondTurn), .reuse)
    }

    func testTheAnswerIsKeptAsTheAppStoresItTrimmed() throws {
        let kept = try keptAfterFirstTurn()
        XCTAssertEqual(kept.turns.last, turn(false, "Four."))
    }

    func testAnythingElseStartsANewSession() throws {
        let kept = try keptAfterFirstTurn()
        let cases: [(String, ApplePrompt.Conversation)] = [
            ("an edited question", conversation([turn(true, "2+3?"), turn(false, "Four.")], "And 3+3?")),
            ("an edited answer", conversation([turn(true, "2+2?"), turn(false, "Five.")], "And 3+3?")),
            ("a deleted message", conversation([], "And 3+3?")),
            ("a deleted answer", conversation([turn(true, "2+2?")], "And 3+3?")),
            ("a compaction", conversation([turn(true, "Summary of the chat. 2+2?"), turn(false, "Four.")], "And 3+3?")),
            ("a regenerated reply", conversation([], "2+2?")),
            ("a longer history", conversation(kept.turns + [turn(true, "Hi"), turn(false, "Hello")], "More?")),
            ("other instructions", conversation(kept.turns, "And 3+3?", instructions: "Be long.")),
        ]
        for (name, next) in cases {
            // The instructions are part of the key: a caller derives it from the same request.
            let nextKey = key(instructions: next.instructions)
            XCTAssertEqual(AppleSessionPlan.make(kept: kept, key: nextKey, next: next), .fresh, name)
        }
    }

    func testAnotherKeyOrNothingKeptStartsANewSession() throws {
        let kept = try keptAfterFirstTurn()
        XCTAssertEqual(AppleSessionPlan.make(kept: kept, key: key(UUID()), next: secondTurn), .fresh)
        XCTAssertEqual(AppleSessionPlan.make(kept: kept, key: key(tools: []), next: secondTurn), .fresh)
        XCTAssertEqual(AppleSessionPlan.make(kept: nil, key: key(), next: secondTurn), .fresh)
    }

    func testNoRecordAfterATurnThatDidNotEndCleanly() {
        let first = conversation([], "2+2?")
        XCTAssertNil(AppleSessionLedger(key: key(), after: first, answer: "Four.", completed: false, toolCalls: 0), "stopped")
        XCTAssertNil(AppleSessionLedger(key: key(), after: first, answer: "Four.", completed: true, toolCalls: 1), "ran a tool")
        XCTAssertNil(AppleSessionLedger(key: key(), after: first, answer: " \n", completed: true, toolCalls: 0), "no answer")
        XCTAssertNotNil(AppleSessionLedger(key: key(), after: first, answer: "Four.", completed: true, toolCalls: 0))
    }

    // MARK: Keeper

    func testACleanTurnIsKeptAndTheNextTurnTakesItOnce() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: true)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        let taken = await keeper.take(key: key(), next: secondTurn)
        XCTAssertEqual(taken, 7)
        let again = await keeper.take(key: key(), next: secondTurn)
        XCTAssertNil(again, "a session serves one turn at a time; it comes back only after a clean turn")
        let reused = await keeper.reusedTurns
        XCTAssertEqual(reused, 1)
    }

    func testAFailedOrCancelledTurnLeavesNothingToTake() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: true)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        // Turn 2 takes the session, then fails or is stopped: the engine hands `keep` no ledger.
        _ = await keeper.take(key: key(), next: secondTurn)
        await keeper.keep(7, ledger: nil)
        let next = conversation(try keptAfterFirstTurn().turns + [turn(true, "And 3+3?"), turn(false, "Six.")], "And 4+4?")
        let taken = await keeper.take(key: key(), next: next)
        XCTAssertNil(taken)
    }

    func testAnotherChatTakesTheSlotAndDropsTheOldSession() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: true)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        let other = await keeper.take(key: key(UUID()), next: secondTurn)
        XCTAssertNil(other)
        let back = await keeper.take(key: key(), next: secondTurn)
        XCTAssertNil(back)
    }

    func testARequestOutsideAChatLeavesTheKeptSessionAlone() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: true)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        let title = await keeper.take(key: nil, next: conversation([], "Name this chat"))
        XCTAssertNil(title)
        let taken = await keeper.take(key: key(), next: secondTurn)
        XCTAssertEqual(taken, 7, "a title or a summary between two turns must not cost the chat its session")
    }

    func testWithTheSwitchOffNothingIsKept() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: false)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        let taken = await keeper.take(key: key(), next: secondTurn)
        XCTAssertNil(taken)
        let kept = await keeper.session(for: chat)
        XCTAssertNil(kept)
    }

    func testAPrewarmFindsTheKeptSessionOfItsChatOnly() async throws {
        let keeper = AppleSessionKeeper<Int>(reuses: true)
        let none = await keeper.session(for: chat)
        XCTAssertNil(none)
        await keeper.keep(7, ledger: try keptAfterFirstTurn())
        let found = await keeper.session(for: chat)
        let other = await keeper.session(for: UUID())
        XCTAssertEqual(found, 7)
        XCTAssertNil(other)
        let taken = await keeper.take(key: key(), next: secondTurn)
        XCTAssertEqual(taken, 7, "looking for it does not take it")
    }
}
