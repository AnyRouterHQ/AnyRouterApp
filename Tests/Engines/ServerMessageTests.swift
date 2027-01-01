import Foundation
import Testing
@testable import AnyRouter

struct ServerMessageTests {
    @Test func theSentenceThatSellsCreditIsLeftOut() {
        let text = "No upstream available for model \"a/b\". Add credit at https://anyrouter.dev/dashboard/credits?topup=1 "
            + "or pick another model at https://anyrouter.dev/models"
        #expect(ServerMessage.withoutPurchaseSteps(text) == "No upstream available for model \"a/b\".")
        #expect(ServerMessage.withoutPurchaseSteps("Too many requests. Retry in 5s, or upgrade for more: https://anyrouter.dev/pricing.")
            == "Too many requests.")
    }

    @Test func otherMessagesStayAsTheyAre() {
        let text = "Model not found.\nSee https://anyrouter.dev/models"
        #expect(ServerMessage.withoutPurchaseSteps(text) == text)
    }

    @Test func aMessageThatOnlySellsGetsPlainWords() {
        #expect(ServerMessage.withoutPurchaseSteps("Please purchase credits at /dashboard/credits") == ServerMessage.fallback)
    }

    @Test func errorBodiesAndStreamsAreCleaned() throws {
        let body = Data(#"{"error":{"message":"Insufficient credits. Add credits at /dashboard/credits, then retry."}}"#.utf8)
        #expect(AnyRouterError.message(from: body, status: 402) == "Insufficient credits.")
        var decoder = ChatChunkDecoder()
        #expect(throws: AnyRouterError.stream("Out of credits.")) {
            _ = try decoder.decode(#"{"error":{"message":"Out of credits. Top up to continue."}}"#)
        }
    }
}
