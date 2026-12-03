import Testing
@testable import AnyRouter

/// The caption under the Chat / Task switch tells the user what the selection will do.
struct ChatModeLogicTests {
    @Test func chatModeSaysItAnswersInOneReply() {
        #expect(ChatModeLogic.caption(isTask: false) == "Answers in one reply")
    }

    @Test func taskModeSaysItCanUseToolsInSteps() {
        #expect(ChatModeLogic.caption(isTask: true) == "Can search, read pages and work in steps")
    }

    @Test func theCaptionFollowsTheSelection() {
        #expect(ChatModeLogic.caption(isTask: true) != ChatModeLogic.caption(isTask: false))
    }
}
