import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U5b: a reply sent with its run goes to AnyRouter as each round exactly as the run sent it, then the answer,
/// so the request after a tool run starts with the run's last request and a provider cache keeps reading.
struct ReplayWireTests {
    private func json(_ objects: [[String: Any]]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: objects, options: [.sortedKeys]), as: UTF8.self)
    }

    @Test func aReplySentWithItsRunIsEachRoundThenTheAnswer() throws {
        let round = AgentRound(
            text: "", calls: [ToolCall(id: "c1", name: "calculator", argumentsJSON: #"{"expression":"2 + 2"}"#)],
            results: [ToolResult(callID: "c1", name: "calculator", text: "4", isError: false)])
        let reply = ModelMessage(id: UUID(), replaying: [round, AgentRound(text: "It is 4.", calls: [], results: [])], createdAt: Date())
        let store = TempAttachments().store
        let wire = AnyRouterEngine.wireMessages(reply, sendsImages: false, store: store)
        #expect(try json(wire) == json(AnyRouterEngine.wireMessages(round) + [["role": "assistant", "content": "It is 4."]]))
        let silent = ModelMessage(id: UUID(), replaying: [round, AgentRound(text: "", calls: [], results: [])], createdAt: Date())
        #expect(try json(AnyRouterEngine.wireMessages(silent, sendsImages: false, store: store)) == json(AnyRouterEngine.wireMessages(round)))
        let plain = ModelMessage(role: .user, content: "Hi")
        #expect(try json(AnyRouterEngine.wireMessages(plain, sendsImages: false, store: store))
            == json([AnyRouterEngine.wireMessage(plain, sendsImages: false, store: store)]))
    }
}
