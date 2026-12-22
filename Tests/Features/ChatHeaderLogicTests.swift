import Testing
@testable import AnyRouter

struct ChatHeaderLogicTests {
    @Test func theTitleShowsOnlyOnceTheChatHasAReply() {
        #expect(ChatHeaderLogic.title("Weekend in Porto", hasReply: true) == "Weekend in Porto")
        #expect(ChatHeaderLogic.title("Weekend in Porto", hasReply: false) == nil, "a question alone still shows the model")
        #expect(ChatHeaderLogic.title(nil, hasReply: true) == nil, "a new chat has no thread yet")
        #expect(ChatHeaderLogic.title("  ", hasReply: true) == nil)
        #expect(ChatHeaderLogic.title(" Trip ", hasReply: true) == "Trip")
    }

    @Test func onlyACloudModelIsMarkedAsCloud() {
        for source in [ModelSource.apple, .gguf, .mlx] {
            let place = ChatHeaderLogic.ModelPlace(source)
            #expect(place.text == "Runs on this device", "\(source) sends nothing away")
            #expect(place.symbol == "iphone")
        }
        let cloud = ChatHeaderLogic.ModelPlace(.anyrouter)
        #expect(cloud.text == "Runs in the cloud")
        #expect(cloud.symbol == "cloud")
    }
}
