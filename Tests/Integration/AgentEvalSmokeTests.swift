import XCTest

@testable import AnyRouter

final class AgentToolEvalSmokeTests: XCTestCase {
    func testToolCallingSetThroughTheRealEngineAndLoop() async throws {
        let ctx = try await GGUFModelSmokeTests.makeContext(toolsOn: true)
        let label = SmokeEnv.external ? "GGUF, model given at run time" : "GGUF, \(ctx.entry.title) \(ctx.entry.quantization ?? "")"
        guard LocalToolFormat.detect(for: ctx.model) != nil else {
            let note = "agent eval tools (\(label)): skipped, this model's family has no tool format, so the app gives it no tools"
            AgentEvalReport.publish(note)
            SmokeReport.record("Agent eval tools", "SKIPPED, the model's family has no tool format")
            throw XCTSkip(note)
        }
        let cases = try AgentEvalFixtures.toolCases()
        let counter = EvalRoundCounter()
        let engine = EvalCountingEngine(base: ctx.engine, counter: counter)
        let result = try await AgentToolEvalRunner.runSet(cases, engine: engine, model: ctx.model, rounds: counter, label: label, section: "tools")

        XCTAssertFalse(result.cases.isEmpty, "no case ran inside the time cap")
        XCTAssertLessThan(result.summary.failed, max(result.summary.ran, 1), "every stream failed, so the harness is broken, not the model")
        for score in result.cases {
            let parsed = score.argsParsed.map { $0 ? "yes" : "no" } ?? "n/a"
            let rounds = score.rounds.map { "\($0)" } ?? "n/a"
            let seconds = String(format: "%.1f s", score.seconds)
            let tool = "tool \(score.chosenTool ?? "none") (want \(score.expectedTool ?? "none")), arguments parsed \(parsed)"
            let answer = "answer \(score.answerPassed ? "passed" : "failed"), wrong calls \(score.wrongToolCalls), rounds \(rounds), \(seconds)"
            SmokeReport.record("Agent eval \(score.id)", tool + ", " + answer)
        }
    }
}

final class AgentMemoryEvalSmokeTests: XCTestCase {
    func testMemorySetRequestsOnTheRealModel() async throws {
        let ctx = try await GGUFModelSmokeTests.makeContext()
        let label = SmokeEnv.external ? "GGUF, model given at run time" : "GGUF, \(ctx.entry.title) \(ctx.entry.quantization ?? "")"
        let cases = try AgentEvalFixtures.memoryCases()
        let judge = AgentEvalJudge.choice(
            key: SmokeEnv.judgeKey, external: SmokeEnv.external, base: SmokeEnv.judgeBase, model: SmokeEnv.judgeModel)
        let result = try await AgentMemoryEvalRunner.runSet(
            cases, model: ctx.model, label: label, section: "memory",
            generate: AgentMemoryEvalRunner.generator(engine: ctx.engine, model: ctx.model), judge: judge)
        XCTAssertEqual(result.cases.count, cases.count, "every prompt got a request")
    }
}
