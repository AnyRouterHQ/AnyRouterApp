import Foundation

/// How a run ended, read from the reply it wrote. A run that hit a limit or gave no answer is failed, never quietly done.
struct AgentRunOutcome: Equatable, Sendable {
    var status: AgentInstanceRunStatus
    var failure: AgentRunFailure?
    var isNothingNew = false
}

enum AgentRunOutcomeLogic {
    /// The answer to a tool call past the agent's limit, for a model that runs its own tool loop.
    static let limitText = "This run has made all the tool calls it may make. Answer with what you have."
    static let summaryLength = 1_000
    /// The tool with which a scheduled run says that there is nothing to tell.
    static let nothingNewName = "nothing_new"

    /// `stopped` means that the user, or the deletion of the chat, ended the reply. Nil without a reply to read.
    /// `asksUser` means that the reply left a question or a result for the user to look at. The bot is told to end there, so
    /// that is how the run ended, also without a last word.
    @MainActor
    static func outcome(of reply: MessageRecord?, stopped: Bool, maxToolRounds: Int, asksUser: Bool = false) -> AgentRunOutcome {
        if let failure = reply?.failure { return AgentRunOutcome(status: .failed, failure: runFailure(failure.kind)) }
        if stopped { return AgentRunOutcome(status: .cancelled) }
        if asksUser { return AgentRunOutcome(status: .done) }
        // The bot is told to end there, so a last word may be missing.
        if let reply, foundNothing(reply) { return AgentRunOutcome(status: .done, isNothingNew: true) }
        guard let reply, !reply.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return AgentRunOutcome(status: .failed, failure: .other)
        }
        // The last round is the answer.
        let rounds = reply.sentRounds.dropLast()
        let worked = rounds.count(where: { $0.calls.contains { $0.name != AgentTaskLogic.updateName } })
        let usedAllRounds = !rounds.isEmpty && (worked >= maxToolRounds || rounds.count >= maxToolRounds + AgentTaskLogic.freeUpdates)
        let usedAllCalls = reply.toolSteps.contains { $0.result?.text == limitText }
        if usedAllRounds || usedAllCalls { return AgentRunOutcome(status: .failed, failure: .toolRoundLimit) }
        if rounds.contains(where: { $0.results.contains { $0.text == Agent.thirdCallText } }) {
            return AgentRunOutcome(status: .failed, failure: .other)
        }
        return AgentRunOutcome(status: .done)
    }

    /// The last thing the run did was to say that there is nothing to tell, and nothing that it did failed. A call made in the
    /// same round as another does not count, because the model had not seen what the other one found.
    @MainActor
    private static func foundNothing(_ reply: MessageRecord) -> Bool {
        let steps = reply.toolSteps
        guard let last = steps.last?.result, last.name == nothingNewName else { return false }
        let isBeside = reply.sentRounds.contains { round in
            round.calls.count > 1 && round.calls.contains { $0.name == nothingNewName }
        }
        return !isBeside && !steps.contains { $0.result?.isError == true }
    }

    static func runFailure(_ kind: ReplyFailure.Kind) -> AgentRunFailure {
        switch kind {
        case .offline: .offline
        case .signedOut: .signedOut
        case .outOfCredits: .noCredit
        case .modelUnavailable, .localOutOfMemory, .localLoadFailed, .localNeedsMemoryCapability: .modelUnavailable
        case .timeout, .rateLimited, .contextTooLong, .toolFailed, .cancelled, .unknown, .interrupted, .declined, .thoughtTooLong: .other
        }
    }

    /// The start of the answer, for the run's row. Nil when there is no text.
    static func summary(of text: String) -> String? {
        let clean = RichBlocks.markdown(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > summaryLength else { return clean.isEmpty ? nil : clean }
        return String(clean.prefix(summaryLength)) + "…"
    }
}
