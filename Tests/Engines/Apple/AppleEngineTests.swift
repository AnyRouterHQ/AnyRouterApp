import XCTest

@testable import AnyRouter

final class AppleEngineTests: XCTestCase {
    func testSnapshotsBecomeAppendOnlyDeltas() {
        var tracker = SnapshotDeltaTracker()
        let snapshots = ["", "Hel", "Hello", "Hello", "Hello, wor", "Hello, world"]
        let deltas = snapshots.compactMap { tracker.delta(for: $0) }
        XCTAssertEqual(deltas, ["Hel", "lo", ", wor", "ld"])
        XCTAssertEqual(deltas.joined(), "Hello, world")
    }

    func testRewrittenSnapshotNeverRepeatsSentText() {
        var tracker = SnapshotDeltaTracker()
        XCTAssertEqual(tracker.delta(for: "Hello"), "Hello")
        // Model rewrote the start: only the new tail is appended.
        XCTAssertEqual(tracker.delta(for: "Jello there"), " there")
        XCTAssertNil(tracker.delta(for: "Jello"))
    }

    private func message(_ role: ModelMessage.Role, _ text: String) -> ModelMessage {
        ModelMessage(id: UUID(), role: role, content: text, createdAt: Date())
    }

    func testSingleUserTurnIsSentAsIs() throws {
        let conversation = try ApplePrompt.split(ModelPrompt(messages: [message(.user, " hi ")]))
        XCTAssertEqual(conversation, ApplePrompt.Conversation(instructions: nil, history: [], question: "hi"))
        XCTAssertEqual(conversation.transcript, "hi")
    }

    func testSystemPromptAndSystemMessagesBecomeInstructions() throws {
        let built = try ApplePrompt.split(
            ModelPrompt(system: "Be brief.", messages: [message(.system, "Use English."), message(.user, "hi")]))
        XCTAssertEqual(built.instructions, "Be brief.\n\nUse English.")
    }

    func testHistoryIsReplayedAsTranscript() throws {
        let built = try ApplePrompt.split(ModelPrompt(messages: [message(.user, "2+2?"), message(.assistant, "4"), message(.user, "and 3+3?")]))
        XCTAssertEqual(built.transcript, "User: 2+2?\n\nAssistant: 4\n\nUser: and 3+3?")
    }

    func testSplitKeepsTheHistoryApartFromTheQuestion() throws {
        let conversation = try ApplePrompt.split(ModelPrompt(
            system: "Be brief.", messages: [message(.user, " 2+2? "), message(.assistant, "4"), message(.user, "and 3+3?")]))
        XCTAssertEqual(conversation, ApplePrompt.Conversation(
            instructions: "Be brief.",
            history: [ApplePrompt.Turn(isUser: true, text: "2+2?"), ApplePrompt.Turn(isUser: false, text: "4")],
            question: "and 3+3?"))
        XCTAssertEqual(conversation.transcript, "User: 2+2?\n\nAssistant: 4\n\nUser: and 3+3?")
    }

    func testRequiresTrailingUserMessage() {
        XCTAssertThrowsError(try ApplePrompt.split(ModelPrompt(messages: [message(.assistant, "x")])))
        XCTAssertThrowsError(try ApplePrompt.split(ModelPrompt(messages: [])))
    }
}
