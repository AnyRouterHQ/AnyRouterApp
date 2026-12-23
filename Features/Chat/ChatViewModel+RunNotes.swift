import Foundation
import SwiftData

extension ChatViewModel {
    func recordingApprover(_ base: any ToolApproving, run: AgentRunRecord, reply: MessageRecord) -> RunRecordingApprover {
        let runID = run.id
        return RunRecordingApprover(
            base: base, decided: AgentRunLogic.decided(reply.toolSteps),
            asking: { [weak self] request in self?.noteAsking(request, runID: runID) },
            answered: { [weak self] request, decision in self?.noteAnswer(request, decision, runID: runID) })
    }

    func noteSubagent(_ steps: [ToolStep], of call: ToolCall, runID: UUID) {
        guard let run = liveRun(runID), let reply = thread?.messages.first(where: { $0.id == run.messageID }) else { return }
        reply.toolSteps = SubagentLogic.nesting(steps, under: call, in: reply.toolSteps)
    }

    /// The rounds the reply's run sent and its answer, for the next turn on this model to send again (agent v2 U5b). The
    /// rounds stay as sent, reasoning included, so the next request starts with the last one; the answer was never sent,
    /// so it goes back without its reasoning. With the Thinking switch on, no round keeps its reasoning.
    func noteSent(_ rounds: [AgentRound], replyID: UUID) {
        guard let thread, !Self.isGone(thread), let reply = thread.messages.first(where: { $0.id == replyID }),
            !Self.isGone(reply)
        else { return }
        var kept = rounds
        for index in kept.indices where index == kept.indices.last || reply.thinkingWasOn == true {
            let answer = ReasoningSplitter.answer(kept[index].text)
            // A device model can write its call inside its reasoning; such a round stays as sent, or its result answers no call.
            if index == kept.indices.last || !answer.isEmpty { kept[index].text = answer }
        }
        reply.sentRounds = kept
    }

    func noteRound(_ text: String, _ calls: [ToolCall], runID: UUID) {
        guard let run = liveRun(runID) else { return }
        run.state.rounds.append(AgentSavedRound(text: text, calls: calls))
        try? save(context)
    }

    func noteAsking(_ request: ToolApprovalRequest, runID: UUID) {
        guard let run = liveRun(runID) else { return }
        run.enter(.awaitingApproval, at: .approve)
        run.state.sideEffects[request.call.id] = request.spec.sideEffect
        run.updatedAt = Date()
        try? save(context)
        askedCallID = request.call.id
        if isUnattended || isAway { park() }
    }

    /// A reply that parks keeps what the model wrote up to its question, which may still be on its way when the question
    /// comes. Only the answer that stopping gives the asked call is dropped.
    func keepsWhileParked(_ delta: ModelPart) -> Bool {
        guard isParked else { return false }
        if case .toolResult(let result) = delta { return result.callID != askedCallID }
        return true
    }

    func noteAnswer(_ request: ToolApprovalRequest, _ decision: ToolDecision, runID: UUID) {
        guard let run = liveRun(runID), let reply = thread?.messages.first(where: { $0.id == run.messageID }) else { return }
        reply.toolSteps = AgentRunLogic.approving(request.call, decision, in: reply.toolSteps)
        run.enter(.running, at: .act)
        run.updatedAt = Date()
        try? save(context)
        agents?.replyGoesOn(reply.id)
    }
}
