import XCTest

@testable import AnyRouter

/// Agent v2 U15's keep-or-drop measurement. Opt in with `RUN_DEVICE_EVALS=1` (for xcodebuild:
/// `TEST_RUNNER_RUN_DEVICE_EVALS=1`) on a device with Apple Intelligence, like `AgentEvalDeviceTests`. It skips everywhere
/// else, with the reason, because the Simulator has no model assets.
///
/// A 3-turn chat runs 5 times with a kept session and 5 times with `reuses: false`, the two arms taking turns so that heat
/// and background load favour neither. Each turn's time to the first token is recorded; turns 2 and 3 decide. The verdict
/// is printed and recorded with `SmokeReport`; it never fails the test. If it says "drop", set
/// `AppleFoundationEngine.reusesSessions` to `false`.
///
/// Both arms run without prewarm and without tools, so the only difference is the session. Prewarm has no arm here: it
/// returns at once and its gain depends on how long the person types, which this loop does not imitate.
final class AppleSessionDeviceTests: XCTestCase {
    private static let runs = 5
    private static let questions = ["Name a fruit.", "Name a color.", "Name an animal."]

    private func requireDevice() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_DEVICE_EVALS"] == "1",
            "On-device evals are opt-in: set RUN_DEVICE_EVALS=1 and run on a device.")
        if let note = AppleFoundationEngine.unavailabilityNote() {
            throw XCTSkip("Apple Foundation Models is unavailable on this host (\(note)). Run it on a device with Apple Intelligence.")
        }
    }

    /// Milliseconds to the first text of each turn of a new 3-turn chat.
    private func chatTimes(model: ModelDescriptor, engine: AppleFoundationEngine, keeper: AppleSessionKeeper<AppleKeptSession>) async throws -> [Double] {
        let apple = AppleChatModel(descriptor: model, pcc: engine.pcc, sessions: keeper)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 40
        let chat = UUID()
        var messages: [ModelMessage] = []
        var times: [Double] = []
        for question in Self.questions {
            messages.append(ModelMessage(role: .user, content: question))
            let request = ModelRequest(prompt: ModelPrompt(messages: messages), settings: params, sessionID: chat)
            var reply = ""
            var first: Double?
            let start = ContinuousClock.now
            for try await part in apple.stream(request) {
                guard case .text(let piece) = part else { continue }
                if first == nil, !piece.isEmpty {
                    let elapsed = start.duration(to: .now).components
                    first = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
                }
                reply += piece
            }
            times.append(try XCTUnwrap(first, "turn \(times.count + 1) streamed no text"))
            messages.append(ModelMessage(role: .assistant, content: reply))
        }
        return times
    }

    func testAKeptSessionAgainstANewOneOverThreeTurns() async throws {
        try requireDevice()
        let engine = AppleFoundationEngine()
        let available = try await engine.availableModels()
        let model = try XCTUnwrap(available.first)
        let reusing = AppleSessionKeeper<AppleKeptSession>(reuses: true)
        let starting = AppleSessionKeeper<AppleKeptSession>(reuses: false)

        // One chat that is not counted loads the model, so the first run of either arm does not pay for it.
        do {
            _ = try await chatTimes(model: model, engine: engine, keeper: starting)
        } catch {
            // Runners report "available" but have no model assets. That is an environment limit, not a pass.
            guard String(describing: error).contains("ModelManagerError") else { throw error }
            let reason = "availability says available, but generation failed because the model assets are missing"
            SmokeReport.record("Apple session reuse A/B", "SKIPPED, \(reason)")
            throw XCTSkip("Apple Foundation Models: \(reason)")
        }

        var reused: [[Double]] = []
        var fresh: [[Double]] = []
        for run in 0..<Self.runs {
            if run % 2 == 0 {
                reused.append(try await chatTimes(model: model, engine: engine, keeper: reusing))
                fresh.append(try await chatTimes(model: model, engine: engine, keeper: starting))
            } else {
                fresh.append(try await chatTimes(model: model, engine: engine, keeper: starting))
                reused.append(try await chatTimes(model: model, engine: engine, keeper: reusing))
            }
        }

        // The measurement means nothing if reuse never engaged: turns 2 and 3 of every run must have gone on in the session.
        let reusedTurns = await reusing.reusedTurns
        let freshReused = await starting.reusedTurns
        XCTAssertEqual(reusedTurns, Self.runs * 2, "turns 2 and 3 of each reused run go on in the kept session")
        XCTAssertEqual(freshReused, 0)

        let results = [2, 3].map { turn in
            AppleSessionABRule.result(
                turn: turn, reused: reused.map { $0[turn - 1] }, fresh: fresh.map { $0[turn - 1] })
        }
        let verdict = AppleSessionABRule.verdict(results)
        let summary = AppleSessionABRule.summary(results, verdict: verdict)
        let turnOne = "turn 1 (new session in both arms): reused arm \(Int(AppleSessionABRule.median(reused.map { $0[0] }))) ms, fresh arm \(Int(AppleSessionABRule.median(fresh.map { $0[0] }))) ms"
        print("Apple session reuse A/B (\(Self.runs) runs each). \(turnOne). \(summary)")
        print("reused runs, ms per turn: \(reused)")
        print("fresh runs, ms per turn: \(fresh)")
        SmokeReport.record("Apple session reuse A/B", "\(turnOne). \(summary)")
    }
}
