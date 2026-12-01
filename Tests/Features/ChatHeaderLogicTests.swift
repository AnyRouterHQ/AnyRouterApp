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

    @Test func aLongTitleStopsBeforeTheTrailingButtons() {
        let phone = CGFloat(402)
        let withNewChat = ChatHeaderLogic.titleWidth(screen: phone, showsNewChat: true)
        let without = ChatHeaderLogic.titleWidth(screen: phone, showsNewChat: false)
        #expect(withNewChat == 142)
        #expect(without == 212)
        #expect(withNewChat + ChatHeaderLogic.trailingReserve + ChatHeaderLogic.newChatExtra == phone)
        #expect(without < phone - 44, "the More button stays past the title")
    }

    @Test func aNarrowWindowKeepsAReadableTitle() {
        #expect(ChatHeaderLogic.titleWidth(screen: 100, showsNewChat: true) == ChatHeaderLogic.minimumWidth)
    }
}
