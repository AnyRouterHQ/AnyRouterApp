import CoreGraphics
import Testing
@testable import AnyRouter

/// The top bar shows the chat's title once a reply exists, with the model name under it.
struct ChatHeaderLogicTests {
    @Test func theTitleShowsOnlyOnceTheChatHasAReply() {
        #expect(ChatHeaderLogic.title("Weekend in Porto", hasReply: true) == "Weekend in Porto")
        #expect(ChatHeaderLogic.title("Weekend in Porto", hasReply: false) == nil, "a question alone still shows the model")
        #expect(ChatHeaderLogic.title(nil, hasReply: true) == nil, "a new chat has no thread yet")
        #expect(ChatHeaderLogic.title("  ", hasReply: true) == nil)
        #expect(ChatHeaderLogic.title(" Trip ", hasReply: true) == "Trip")
    }

    @Test func theTitleFillsTheGapUpToTheNextControl() {
        let moreOnly = ChatHeaderLogic.availableWidth(titleMinX: 64, trailingMinX: 348)
        #expect(moreOnly == 348 - 64 - ChatHeaderLogic.titleSpacing)
        let withNewChat = ChatHeaderLogic.availableWidth(
            titleMinX: 64,
            trailingMinX: ChatHeaderLogic.trailingEdge(newChatMinX: 300, moreMinX: 348))
        #expect(withNewChat == 300 - 64 - ChatHeaderLogic.titleSpacing)
        #expect(ChatHeaderLogic.availableWidth(titleMinX: nil, trailingMinX: 348) == nil)
        #expect(ChatHeaderLogic.availableWidth(titleMinX: 64, trailingMinX: 64) == nil, "no room means no width yet")
    }

    @Test func newChatIsTheNearerTrailingEdge() {
        #expect(ChatHeaderLogic.trailingEdge(newChatMinX: 280, moreMinX: 340) == 280)
        #expect(ChatHeaderLogic.trailingEdge(newChatMinX: nil, moreMinX: 340) == 340)
        #expect(ChatHeaderLogic.trailingEdge(newChatMinX: nil, moreMinX: nil) == nil)
    }
}
