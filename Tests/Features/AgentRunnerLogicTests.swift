import Foundation
import SwiftData
import Testing
@testable import AnyRouter

struct AgentRunnerLogicTests {
    private let models = [
        agentTestModel("apple/foundation", .apple), agentTestModel("anyrouter/auto", .anyrouter), agentTestModel("gguf/small", .gguf),
        agentTestModel("mlx/removed", .mlx, installed: false),
    ]

    private func pick(
        _ ref: String?, fallback: String? = nil, from list: [ModelDescriptor]? = nil,
        _ conditions: AgentRunConditions = AgentRunConditions()
    ) -> Result<String, AgentModelBlock> {
        var setup = AgentConfig()
        setup.fallbackModelRef = fallback
        return AgentRunnerLogic.model(for: setup, modelRef: ref, in: list ?? models, conditions: conditions).map(\.id)
    }

    @Test func aRunUsesTheAgentsOwnModel() {
        #expect(pick(nil) == .success("apple/foundation"))
        #expect(pick("gguf/small") == .success("gguf/small"))
        #expect(pick("anyrouter/auto", fallback: "apple/foundation") == .success("anyrouter/auto"))
        #expect(pick("apple/foundation", AgentRunConditions(isOnline: false, isSignedIn: false, isCloudAllowed: false))
            == .success("apple/foundation"))
    }

    @Test func aModelThatCannotRunIsNeverReplacedInSilence() {
        #expect(pick("mlx/removed", fallback: "apple/foundation") == .failure(.unavailable))
        #expect(pick("gguf/gone") == .failure(.unavailable))
        #expect(pick("anyrouter/gone") == .failure(.unavailable))
        #expect(pick("anyrouter/auto", from: [agentTestModel("apple/foundation", .apple)]) == .failure(.offline), "no cloud list yet")
        #expect(pick("anyrouter/auto", AgentRunConditions(isSignedIn: false)) == .failure(.signedOut))
        #expect(pick("anyrouter/auto", AgentRunConditions(isOnline: false)) == .failure(.offline))
        #expect(pick("anyrouter/auto", AgentRunConditions(isCloudAllowed: false)) == .failure(.notAllowed))
        let cloud = agentTestModel(ApplePCCLogic.modelID, .apple)
        #expect(pick(cloud.id, from: [cloud], AgentRunConditions(isOnline: false)) == .failure(.offline))
    }

    @Test func aDownloadedModelNeedsTheAppOrAFallback() {
        let background = AgentRunConditions(isInBackground: true)
        #expect(pick("gguf/small", background) == .failure(.needsApp))
        #expect(pick("gguf/small", fallback: "mlx/removed", background) == .failure(.needsApp))
        #expect(pick("gguf/small", fallback: "apple/foundation", background) == .success("apple/foundation"))
        #expect(pick("anyrouter/auto", fallback: "apple/foundation", background) == .success("anyrouter/auto"))
    }

    @Test func whatPassesByItselfWaitsAndTheRestIsRecorded() {
        let blocks: [AgentModelBlock] = [.offline, .signedOut, .unavailable, .notAllowed, .needsApp]
        #expect(blocks.map { $0.failure(inBackground: false) } == [nil, .signedOut, .modelUnavailable, .modelUnavailable, nil])
        #expect(blocks.compactMap { $0.failure(inBackground: true) }.isEmpty, "the app can say it better")
        #expect(Set(blocks.map(\.message)).count == blocks.count)
    }

    // MARK: - Limits

    @Test func textIsCutToWhatTheServerTakes() {
        #expect(AgentLimits.clip("short", to: 5) == "short" && AgentLimits.clip("longer", to: 5) == "longe")
        #expect(AgentLimits.clip("ab👩‍🚀", to: 5) == "ab", "a character is not cut in two")
    }

    // MARK: - Memory

    @Test func aBlockHoldsTheNewestNotesThatFit() {
        #expect(AgentMemoryLogic.block([], budget: 100) == nil)
        #expect(AgentMemoryLogic.block(["Likes tea"], budget: 1) == nil)
        let long = String(repeating: "word ", count: 400)
        #expect(AgentMemoryLogic.block([long, "Likes\ntea"], budget: 100) == AgentMemoryLogic.heading + "\n- Likes tea")
    }

    @Test func recallFindsByWordsOrListsTheNewest() {
        let items = [AgentMemoryLogic.Item(id: "1", text: "Has a cat"), AgentMemoryLogic.Item(id: "2", text: "Likes green tea")]
        #expect(AgentMemoryLogic.found("", in: items) == items)
        #expect(AgentMemoryLogic.found("green tea", in: items).map(\.id) == ["2"])
        #expect(AgentMemoryLogic.render(items) == "- [1] Has a cat\n- [2] Likes green tea")
        #expect(AgentMemoryLogic.render([]) == "Nothing in memory matches.")
    }
}

@MainActor
struct AgentRunOutcomeLogicTests {
    private let context: ModelContext

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func reply(_ text: String, rounds: [AgentRound] = []) -> MessageRecord {
        let message = MessageRecord(role: .assistant, content: text)
        context.insert(message)
        message.sentRounds = rounds
        return message
    }

    private func outcome(_ reply: MessageRecord?, stopped: Bool = false) -> AgentRunOutcome {
        AgentRunOutcomeLogic.outcome(of: reply, stopped: stopped, maxToolRounds: 2)
    }

    @Test func onlyAnAnswerWithinTheLimitsIsDone() {
        let answer = AgentRound(text: "Done", calls: [], results: [])
        let call = ToolCall(id: "c1", name: "look", argumentsJSON: "{}")
        func round(_ text: String = "ok") -> AgentRound {
            AgentRound(text: "", calls: [call], results: [ToolResult(callID: "c1", name: "look", text: text, isError: false)])
        }
        let failed = AgentRunOutcome(status: .failed, failure: .other)
        #expect(outcome(reply("Done")) == AgentRunOutcome(status: .done))
        #expect(outcome(reply("Done", rounds: [round(), answer])) == AgentRunOutcome(status: .done))
        #expect(outcome(reply("Done", rounds: [round(), round(), answer])) == AgentRunOutcome(status: .failed, failure: .toolRoundLimit))
        #expect(outcome(reply("Done", rounds: [round(Agent.thirdCallText), answer])) == failed, "it went around in circles")
        #expect(outcome(reply(" ")) == failed && outcome(nil) == failed)
        #expect(outcome(reply("Do"), stopped: true) == AgentRunOutcome(status: .cancelled))
        #expect(outcome(nil, stopped: true) == AgentRunOutcome(status: .cancelled))
        let held = reply("Done")
        held.toolSteps = [
            ToolStep(call: call, result: ToolResult(callID: "c1", name: "look", text: AgentRunOutcomeLogic.limitText, isError: true))
        ]
        #expect(outcome(held) == AgentRunOutcome(status: .failed, failure: .toolRoundLimit))
        let offline = reply("Do")
        offline.failure = ReplyFailure(kind: .offline, detail: "No connection")
        #expect(outcome(offline, stopped: true) == AgentRunOutcome(status: .failed, failure: .offline))
    }

    @Test func everyFailureOfAReplyHasACode() {
        let codes = ReplyFailure.Kind.allCases.map(AgentRunOutcomeLogic.runFailure)
        #expect(Set(codes) == [.offline, .signedOut, .noCredit, .modelUnavailable, .other])
    }

    @Test func aSummaryIsTheStartOfTheAnswer() {
        #expect(AgentRunOutcomeLogic.summary(of: " \n") == nil && AgentRunOutcomeLogic.summary(of: " Two stories. ") == "Two stories.")
        let long = AgentRunOutcomeLogic.summary(of: String(repeating: "a", count: 1_001))
        #expect(long == String(repeating: "a", count: 1_000) + "…")
    }
}
