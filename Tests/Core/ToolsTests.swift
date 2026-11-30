import XCTest

@testable import AnyRouter

final class ToolsTests: XCTestCase {
    /// Engine that only knows the plain `stream`, like the on-device engines today.
    private struct PlainEngine: ModelProvider {
        var source: ModelSource { .gguf }
        func availableModels() async throws -> [ModelDescriptor] { [] }
        func model(for model: ModelDescriptor) -> any ChatModel {
            ScriptedModel(model) { request in
                AsyncThrowingStream { continuation in
                    continuation.yield(.text("plain"))
                    continuation.yield(.finish(reason: "stop"))
                    continuation.finish()
                }
            }
        }
    }

    private struct NoTools: ToolHost {
        var specs: [ToolSpec] { [] }
        func execute(_ call: ToolCall) async -> ToolResult {
            ToolResult(callID: call.id, name: call.name, text: "", isError: false)
        }
    }

    func testEngineWithoutToolSupportStreamsPlainTextWhenGivenAHost() async throws {
        let model = ModelDescriptor(
            id: "gguf/x", source: .gguf, displayName: "x", contextLength: nil,
            capabilities: [.chat], sizeBytes: nil, isInstalled: true
        )
        var deltas: [ModelPart] = []
        let stream = Agent(model: PlainEngine().model(for: model), prompt: ModelPrompt(messages: []), host: NoTools()).run()
        for try await delta in stream { deltas.append(delta) }
        XCTAssertEqual(deltas, [.text("plain"), .finish(reason: "stop")])
    }

    func testToolStepRoundTripsAndIsIdentifiedByItsCall() throws {
        let call = ToolCall(id: "call_1", name: "web_search", argumentsJSON: #"{"q":"swift"}"#)
        let result = ToolResult(callID: "call_1", name: "web_search", text: "3 hits", isError: false)
        let step = ToolStep(call: call, result: result)
        XCTAssertEqual(step.id, "call_1")
        let decoded = try JSONDecoder().decode(ToolStep.self, from: JSONEncoder().encode(step))
        XCTAssertEqual(decoded, step)

        let spec = ToolSpec(name: "web_search", title: nil, description: "Search", schema: "{}", isReadOnly: true)
        XCTAssertEqual(spec.id, "web_search")
    }

    /// The JSON a build before device tools D1 saved: a phone's old chats must still read, with nothing to show.
    func testAResultSavedBeforeDisplayExistedStillReads() throws {
        let saved = #"{"callID":"c1","name":"decide","text":"Yes (87%)","isError":false,"costUSD":0.5}"#
        let result = try JSONDecoder().decode(ToolResult.self, from: Data(saved.utf8))
        XCTAssertEqual(result, ToolResult(callID: "c1", name: "decide", text: "Yes (87%)", isError: false, costUSD: Decimal(0.5)))
        XCTAssertNil(result.display)
    }

    func testWhatARowShowsIsSavedWithTheResult() throws {
        for display in [ToolDisplay.photos(["A1B2/L0/001", "C3D4/L0/001"]), .openSettings] {
            let result = ToolResult(callID: "c1", name: "photos", text: "2 photos", isError: false, display: display)
            let decoded = try JSONDecoder().decode(ToolResult.self, from: JSONEncoder().encode(result))
            XCTAssertEqual(decoded.display, display)
            XCTAssertEqual(decoded, result)
        }
    }
}
