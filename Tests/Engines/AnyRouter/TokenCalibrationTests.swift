import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U19: the cloud's token estimate follows what the provider counted.
struct TokenCalibrationTests {
    @Test func theNextEstimateIsScaledByTheLastRealCountOverItsEstimate() {
        let calibration = TokenCalibration()
        #expect(calibration.scaled(1_000, for: "a") == 1_000, "nothing counted yet")
        calibration.record(real: 1_250, estimate: 1_000, for: "a")
        #expect(calibration.scaled(2_000, for: "a") == 2_500)
        calibration.record(real: 750, estimate: 1_000, for: "a")
        #expect(calibration.scaled(2_000, for: "a") == 1_500, "the last round counts, not an average")
        #expect(calibration.scaled(2_000, for: "b") == 2_000, "each model has its own")
    }

    @Test func aCountingMistakeIsHeldToTheRangeAndARoundWithoutACountChangesNothing() {
        let calibration = TokenCalibration()
        calibration.record(real: 100_000, estimate: 10, for: "a")
        #expect(calibration.scaled(100, for: "a") == 400)
        calibration.record(real: 1, estimate: 10_000, for: "a")
        #expect(calibration.scaled(100, for: "a") == 25)
        calibration.record(real: 0, estimate: 100, for: "a")
        calibration.record(real: 100, estimate: 0, for: "a")
        #expect(calibration.scaled(100, for: "a") == 25)
        #expect(calibration.scaled(3, for: "a") == 1, "rounded up")
    }

    /// The engine records each round's prompt_tokens against its own estimate of that request, so the model's count of
    /// the next request, which clearing and compaction read, follows the provider.
    @Test func aRoundsPromptTokensCalibrateTheModelsCount() async throws {
        let api = StubbedAPI { _ in
            let events = [#"{"choices":[{"delta":{"content":"Hi"}}]}"#, #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#,
                          #"{"choices":[],"usage":{"prompt_tokens":30,"completion_tokens":2}}"#, "[DONE]"]
            return StubRegistry.Reply(body: Data(events.map { "data: \($0)\n\n" }.joined().utf8))
        }
        let engine = AnyRouterEngine(tokens: FakeTokens("k"), config: api.config, session: api.session)
        let descriptor = testModel(id: "anyrouter/test/calibrated", source: .anyrouter)
        let model = engine.model(for: descriptor)
        let request = ModelRequest(prompt: ModelPrompt(system: "Be brief.", messages: [ModelMessage(role: .user, content: "Hello there")]))
        let estimate = AnyRouterModel.estimate(request)
        #expect(estimate == 15)
        #expect(model.countTokens(request) == estimate, "before any round, the estimate")
        for try await _ in model.stream(request) {}
        #expect(model.countTokens(request) == 30, "the provider counted twice the estimate")
        #expect(engine.model(for: descriptor).countTokens(request) == 30, "a new model value of the same engine keeps it")
        #expect(engine.model(for: testModel(id: "anyrouter/test/other", source: .anyrouter)).countTokens(request) == estimate)
    }
}
