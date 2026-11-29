import XCTest

@testable import AnyRouter

/// The on-device list for LA11 (like `AppleToolEvalTests`): the same fixture on Apple's model and on an installed MLX model.
/// Opt in with `RUN_DEVICE_EVALS=1` in the test process (for xcodebuild: `TEST_RUNNER_RUN_DEVICE_EVALS=1`). Both skip
/// everywhere else, with the reason. Apple runs its own tool loop, so its rounds are not counted.
final class AgentEvalDeviceTests: XCTestCase {
    private func requireOptIn() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_DEVICE_EVALS"] == "1",
            "On-device evals are opt-in: set RUN_DEVICE_EVALS=1 and run on a device.")
    }

    func testAppleModelRunsTheToolSet() async throws {
        try requireOptIn()
        if let note = AppleFoundationEngine.unavailabilityNote() {
            throw XCTSkip("Apple Foundation Models is unavailable on this host (\(note)). Run it on a device with Apple Intelligence.")
        }
        let engine = AppleFoundationEngine()
        let available = try await engine.availableModels()
        let model = try XCTUnwrap(available.first)
        let result = try await AgentToolEvalRunner.runSet(
            try AgentEvalFixtures.toolCases(), engine: engine, model: model, rounds: nil, label: "Apple Foundation Models", section: "toolsApple")
        XCTAssertFalse(result.cases.isEmpty, "no case ran inside the time cap")
    }

    func testAppleModelRunsTheMemorySet() async throws {
        try requireOptIn()
        if let note = AppleFoundationEngine.unavailabilityNote() {
            throw XCTSkip("Apple Foundation Models is unavailable on this host (\(note)). Run it on a device with Apple Intelligence.")
        }
        let engine = AppleFoundationEngine()
        let available = try await engine.availableModels()
        let model = try XCTUnwrap(available.first)
        let judge = AgentEvalJudge.choice(key: SmokeEnv.judgeKey, external: false, base: SmokeEnv.judgeBase, model: SmokeEnv.judgeModel)
        let result = try await AgentMemoryEvalRunner.runSet(
            try AgentEvalFixtures.memoryCases(), model: model, label: "Apple Foundation Models", section: "memoryApple",
            generate: AgentMemoryEvalRunner.generator(engine: engine, model: model), judge: judge)
        XCTAssertEqual(result.cases.count, 10)
    }

    func testInstalledMLXModelRunsTheMemorySet() async throws {
        try requireOptIn()
        guard case .available = MLXEngine.availability else { throw XCTSkip("MLX needs a device with a GPU, not the Simulator.") }
        let mlx = MLXEngine()
        let installed = try await mlx.availableModels().filter { $0.isInstalled }
        let model = try XCTUnwrap(installed.first, "no MLX model is installed")
        let judge = AgentEvalJudge.choice(key: SmokeEnv.judgeKey, external: false, base: SmokeEnv.judgeBase, model: SmokeEnv.judgeModel)
        let result = try await AgentMemoryEvalRunner.runSet(
            try AgentEvalFixtures.memoryCases(), model: model, label: "MLX, \(model.displayName)", section: "memoryMLX",
            generate: AgentMemoryEvalRunner.generator(engine: mlx, model: model), judge: judge)
        XCTAssertEqual(result.cases.count, 10)
    }

    /// Agent v2 U14: decoded over prompt for each turn of a 3-turn chat on an installed MLX model, as the GGUF smoke test
    /// reads it. Turn 1 reads 1.00, since its session is new; turns 2 and 3 must read 0.35 or less, because the model goes
    /// on in the session it kept. The same chat without a session id is the baseline: every turn reads 1.00.
    func testInstalledMLXModelKeepsItsSessionAcrossTheTurnsOfAChat() async throws {
        try requireOptIn()
        guard case .available = MLXEngine.availability else { throw XCTSkip("MLX needs a device with a GPU, not the Simulator.") }
        let mlx = MLXEngine()
        let installed = try await mlx.availableModels().filter { $0.isInstalled }
        let model = try XCTUnwrap(installed.first, "no MLX model is installed")
        func ratios(sessionID: UUID?) async throws -> [Double] {
            var params = GenerationParams()
            params.temperature = 0
            params.maxTokens = 32
            var messages: [ModelMessage] = []
            var result: [Double] = []
            for question in ["Name a fruit.", "Name a color.", "Name an animal."] {
                messages.append(ModelMessage(role: .user, content: question))
                var reply = ""
                var usage: Usage?
                let request = ModelRequest(prompt: ModelPrompt(messages: messages), settings: params, sessionID: sessionID)
                for try await part in mlx.model(for: model).stream(request) {
                    switch part {
                    case .text(let piece): reply += piece
                    case .usage(let next): usage = next
                    default: break
                    }
                }
                let seen = try XCTUnwrap(usage)
                let decoded = try XCTUnwrap(seen.decoded, "the engine reports what it decoded")
                XCTAssertGreaterThan(seen.input, 0)
                result.append(Double(decoded) / Double(seen.input))
                messages.append(ModelMessage(role: .assistant, content: reply))
            }
            return result
        }
        let fresh = try await ratios(sessionID: nil)
        let kept = try await ratios(sessionID: UUID())
        SmokeReport.record("MLX decoded/prompt per turn, no session", fresh.map { String(format: "%.2f", $0) }.joined(separator: ", "))
        SmokeReport.record("MLX decoded/prompt per turn, kept session", kept.map { String(format: "%.2f", $0) }.joined(separator: ", "))
        XCTAssertTrue(fresh.allSatisfy { $0 == 1 }, "without a session id every turn reads its whole prompt: \(fresh)")
        XCTAssertEqual(kept[0], 1, accuracy: 0.001)
        XCTAssertLessThanOrEqual(kept[1], 0.35)
        XCTAssertLessThanOrEqual(kept[2], 0.35)
    }

    func testInstalledMLXModelRunsTheToolSet() async throws {
        try requireOptIn()
        guard case .available = MLXEngine.availability else { throw XCTSkip("MLX needs a device with a GPU, not the Simulator.") }
        let mlx = MLXEngine(isToolsEnabled: { true })
        let installed = try await mlx.availableModels().filter { $0.isInstalled && LocalToolFormat.detect(for: $0) != nil }
        let model = try XCTUnwrap(installed.first, "no installed MLX model has a tool format (Qwen, Gemma or Llama 3)")
        let counter = EvalRoundCounter()
        let engine = EvalCountingEngine(base: mlx, counter: counter)
        let result = try await AgentToolEvalRunner.runSet(
            try AgentEvalFixtures.toolCases(), engine: engine, model: model, rounds: counter, label: "MLX, \(model.displayName)", section: "toolsMLX")
        XCTAssertFalse(result.cases.isEmpty, "no case ran inside the time cap")
    }
}
