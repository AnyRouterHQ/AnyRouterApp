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
        #expect(pick(cloud.id, from: [cloud], AgentRunConditions(isCloudAllowed: false)) == .success(cloud.id), "Apple is asked about apart")
        #expect(pick(cloud.id, from: [cloud], AgentRunConditions(isAppleCloudAllowed: false)) == .failure(.appleNotAllowed))
    }

    @Test func aDownloadedModelNeedsTheAppOrAFallback() {
        let background = AgentRunConditions(isInBackground: true)
        #expect(pick("gguf/small", background) == .failure(.needsApp))
        #expect(pick("gguf/small", fallback: "mlx/removed", background) == .failure(.needsApp))
        #expect(pick("gguf/small", fallback: "apple/foundation", background) == .success("apple/foundation"))
        #expect(pick("anyrouter/auto", fallback: "apple/foundation", background) == .success("anyrouter/auto"))
    }

    @Test func onlyACloudModelNeedsAConnectionInTheBackground() {
        let withFallback = AgentConfig(fallbackModelRef: "anyrouter/auto")
        #expect(AgentRunnerLogic.needsNetwork(AgentConfig(), modelRef: "anyrouter/auto"))
        #expect(!AgentRunnerLogic.needsNetwork(AgentConfig(), modelRef: nil), "a bot without a model uses Apple's")
        #expect(!AgentRunnerLogic.needsNetwork(AgentConfig(), modelRef: "gguf/small"))
        #expect(AgentRunnerLogic.needsNetwork(withFallback, modelRef: "gguf/small"), "the fallback runs in its place")
    }

    @Test func whatPassesByItselfWaitsAndTheRestIsRecorded() {
        let blocks: [AgentModelBlock] = [.offline, .signedOut, .unavailable, .notAllowed, .appleNotAllowed, .needsApp]
        #expect(blocks.map { $0.dueRun(inBackground: false) } == [.waits, .isHeld, .isHeld, .isHeld, .isHeld, .waits])
        #expect(blocks.allSatisfy { $0.dueRun(inBackground: true) == .waits }, "the app can say it better")
        #expect(Set(blocks.map(\.message)).count == blocks.count)
    }

    @Test func aHeldSlotWaitsForTheNextOneOrADay() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let hour: TimeInterval = 3_600
        func held(
            _ rule: AgentScheduleRule, after seconds: TimeInterval, ran: Date? = nil, from: Date? = nil
        ) -> AgentRunnerLogic.HeldSlot {
            let timing = AgentScheduleTiming(
                rule: rule, timeZone: .gmt, createdAt: start, activeFrom: from ?? start, lastRunAt: ran)
            return AgentRunnerLogic.heldSlot(start + hour, of: timing, now: start + seconds)
        }
        let hourly = AgentScheduleRule.interval(minutes: 60)
        #expect(held(hourly, after: hour) == .waits && held(hourly, after: 2 * hour) == .isOver)
        #expect(held(hourly, after: 2 * hour, ran: start) == .isOver, "an earlier slot says nothing about this one")
        #expect(held(hourly, after: 2 * hour, ran: start + hour) == .isGone, "another device ran it")
        #expect(held(hourly, after: 2 * hour, from: start + hour + 1) == .isGone, "the schedule was changed since")
        #expect(held(hourly, after: 60) == .isGone, "the clock went back")
        let once = AgentScheduleRule.once(start + hour)
        #expect(held(once, after: 24 * hour) == .waits && held(once, after: 25 * hour) == .isOver)
        #expect(held(once, after: 25 * hour, ran: start + hour) == .isGone)
        #expect(AgentRunnerLogic.heldSlot(start, of: nil, now: start) == .isGone, "switched off")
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

    @Test func roundsThatOnlySayHowFarATaskIsAreNotWork() {
        func round(_ name: String) -> AgentRound {
            AgentRound(text: "", calls: [ToolCall(id: "c1", name: name, argumentsJSON: "{}")], results: [])
        }
        let update = round(AgentTaskLogic.updateName), answer = AgentRound(text: "Done", calls: [], results: [])
        #expect(outcome(reply("Done", rounds: [update, round("look"), update, answer])) == AgentRunOutcome(status: .done))
        let limit = AgentRunOutcome(status: .failed, failure: .toolRoundLimit)
        #expect(outcome(reply("Done", rounds: [update, round("look"), round("look"), answer])) == limit)
        let endless = Array(repeating: update, count: 2 + AgentTaskLogic.freeUpdates) + [answer]
        #expect(outcome(reply("Done", rounds: endless)) == limit)
    }

    private func step(_ name: String, isError: Bool = false) -> ToolStep {
        ToolStep(
            call: ToolCall(id: name, name: name, argumentsJSON: "{}"),
            result: ToolResult(callID: name, name: name, text: "ok", isError: isError))
    }

    private func saidNothing(_ text: String, _ steps: [ToolStep]? = nil) -> AgentRunOutcome {
        let message = reply(text)
        message.toolSteps = steps ?? [step("look"), step(AgentRunOutcomeLogic.nothingNewName)]
        return outcome(message)
    }

    @Test func aRunIsQuietOnlyWithTheCallAndNoWordOfItsOwn() {
        let quiet = AgentRunOutcome(status: .done, isNothingNew: true)
        #expect(saidNothing("") == quiet && saidNothing(" \n ") == quiet)
        #expect(saidNothing("Nothing new.") == AgentRunOutcome(status: .done), "also when the words say the same")
        // The reply holds what was written before and after the call.
        #expect(saidNothing("Should I send it?") == AgentRunOutcome(status: .done))
        #expect(saidNothing("", [step("look")]) == AgentRunOutcome(status: .failed, failure: .other), "silence alone is no answer")
        let nothingNew = AgentRunOutcomeLogic.nothingNewName
        #expect(saidNothing("", [step(nothingNew), step("look")]) == AgentRunOutcome(status: .done), "it went on to do more")
    }

    @Test func aRunWhereSomethingFailedIsNeverQuiet() {
        let nothingNew = AgentRunOutcomeLogic.nothingNewName
        let failed = AgentRunOutcome(status: .failed, failure: .other)
        #expect(saidNothing("", [step("look", isError: true), step(nothingNew)]) == failed)
        #expect(saidNothing("", [step(nothingNew, isError: true)]) == failed)
        let offline = reply("")
        offline.toolSteps = [step(nothingNew)]
        offline.failure = ReplyFailure(kind: .offline, detail: "No connection")
        #expect(outcome(offline) == AgentRunOutcome(status: .failed, failure: .offline))
        let stopped = reply("")
        stopped.toolSteps = [step(nothingNew)]
        #expect(outcome(stopped, stopped: true) == AgentRunOutcome(status: .cancelled))
    }

    /// With words, the call takes no tool round from the work.
    @Test func sayingThatNothingIsNewIsNotWork() {
        func round(_ name: String) -> AgentRound {
            AgentRound(text: "", calls: [ToolCall(id: "c1", name: name, argumentsJSON: "{}")], results: [])
        }
        let answer = AgentRound(text: "News.", calls: [], results: [])
        let rounds = [round("look"), round(AgentRunOutcomeLogic.nothingNewName), answer]
        #expect(outcome(reply("News.", rounds: rounds)) == AgentRunOutcome(status: .done))
    }

    @Test func aQuestionForTheUserEndsARunWithoutALastWord() {
        func asking(_ reply: MessageRecord?, stopped: Bool = false) -> AgentRunOutcome {
            AgentRunOutcomeLogic.outcome(of: reply, stopped: stopped, maxToolRounds: 2, asksUser: true)
        }
        #expect(asking(reply("")) == AgentRunOutcome(status: .done))
        #expect(asking(reply(""), stopped: true) == AgentRunOutcome(status: .cancelled))
        let offline = reply("")
        offline.failure = ReplyFailure(kind: .offline, detail: "No connection")
        #expect(asking(offline) == AgentRunOutcome(status: .failed, failure: .offline))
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
