import Testing
@testable import AnyRouter

struct ChatModeLogicTests {
    @Test func chatModeSaysItAnswersInOneReplyWithoutTools() {
        #expect(ChatModeLogic.title(isTask: false) == "Chat")
        #expect(ChatModeLogic.caption(isTask: false) == "One reply, no tools")
    }

    @Test func taskModeSaysItWorksInSteps() {
        #expect(ChatModeLogic.title(isTask: true) == "Task")
        #expect(ChatModeLogic.caption(isTask: true) == "Searches, reads, works in steps")
    }

    @Test func theTwoModesLookDifferent() {
        #expect(ChatModeLogic.symbol(isTask: true) != ChatModeLogic.symbol(isTask: false))
    }
}
