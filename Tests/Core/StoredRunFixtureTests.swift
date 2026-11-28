import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 K1b: the message contract changes, and what is already saved on phones must still read. These fixtures are
/// the JSON the build before K1b writes: a reply's tool steps (with a subagent's child step, a cost and an approval) and a
/// run paused for approval. Every K1b wave keeps them green; a wave that has to change them breaks saved chats.
struct StoredRunFixtureTests {
    private let steps = #"""
    [{"call":{"id":"c1","name":"delegate","argumentsJSON":"{\"task\":\"find the docs\"}"},
    "result":{"callID":"c1","name":"delegate","text":"Actors run one call at a time.","isError":false,
    "costUSD":0.5,"promptTokens":300,"completionTokens":30},"sourceID":"device",
    "children":[{"call":{"id":"s1","name":"web_search","argumentsJSON":"{\"query\":\"swift actors\"}"},
    "result":{"callID":"s1","name":"web_search","text":"Actors isolate state.","isError":false}}],
    "approval":"allowOnce"},
    {"call":{"id":"c2","name":"send_email","argumentsJSON":"{}"},"sourceID":"device"}]
    """#

    private let pausedRun = #"""
    {"rounds":[{"text":"Let me send it. ","calls":[{"id":"c2","name":"send_email","argumentsJSON":"{}"}]}],
    "sideEffects":{"c2":"external"}}
    """#

    @Test func aReplysSavedToolStepsStillRead() {
        let record = MessageRecord(role: .assistant, content: "Actors run one call at a time.")
        record.toolTraceData = Data(steps.utf8)
        let read = record.toolSteps
        #expect(read.count == 2)
        #expect(read[0].call == ToolCall(id: "c1", name: "delegate", argumentsJSON: #"{"task":"find the docs"}"#))
        #expect(read[0].result?.costUSD == Decimal(0.5) && read[0].result?.promptTokens == 300)
        #expect(read[0].children?.first?.result?.text == "Actors isolate state.")
        #expect(read[0].approval == .allowOnce && read[0].sourceID == "device")
        #expect(read[1].result == nil, "the call that was waiting when the reply was saved")
    }

    @Test func aRunPausedForApprovalStillReads() {
        let run = AgentRunRecord(threadID: UUID(), messageID: UUID(), modelID: "anyrouter/auto")
        run.status = .awaitingApproval
        run.node = .approve
        run.stateData = Data(pausedRun.utf8)
        #expect(run.state == AgentRunState(
            rounds: [AgentSavedRound(text: "Let me send it. ", calls: [ToolCall(id: "c2", name: "send_email", argumentsJSON: "{}")])],
            sideEffects: ["c2": .external]))
        #expect(run.status == .awaitingApproval && run.node == .approve)
    }
}
