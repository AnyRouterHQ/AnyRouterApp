import Foundation
import Testing
@testable import AnyRouter

struct ModelTextTests {
    private struct Boom: Error {}

    private func model(_ parts: [ModelPart], failing: Bool = false) -> ScriptedModel {
        ScriptedModel(testModel()) { _ in
            AsyncThrowingStream { continuation in
                for part in parts { continuation.yield(part) }
                if failing { continuation.finish(throwing: Boom()) } else { continuation.finish() }
            }
        }
    }

    private let request = ModelRequest(prompt: ModelPrompt(messages: []))

    @Test func joinsTheTextPartsAndDropsEverythingElse() async throws {
        let scripted = model([.reasoning("hmm"), .text("Hel"), .usage(Usage(input: 1, output: 2)), .text("lo"), .finish(reason: "stop")])
        #expect(try await scripted.text(for: request) == "Hello", "only text parts make the answer, in order")
    }

    @Test func aFailedStreamThrows() async {
        let scripted = model([.text("partial")], failing: true)
        await #expect(throws: Boom.self) { try await scripted.text(for: request) }
    }
}
