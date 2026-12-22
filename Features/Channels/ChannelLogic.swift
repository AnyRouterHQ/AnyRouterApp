import Foundation

enum ChannelLimits {
    static let members = 2...4
    static let parts = 3
    static let toolRounds = 4
    /// Plan, parts and answer.
    static let steps = 5
    static let cloudTokens = 60_000
    static let workSeconds = 600.0
    /// Of one task, so that one which hangs leaves time for the rest.
    static let taskSeconds = 240.0
    static let cards = 3
    /// Characters of a line of the plan.
    static let instructionLength = 400
    /// The newest requests of a channel that keep the chats behind their answers.
    static let keptRequests = 20
}

/// What a request does next.
enum ChannelStep: Equatable, Sendable {
    case plan
    case run(taskID: String)
    case answer
    case finish(ChannelFailure?)
}

/// Runs a channel. No output of a model can name the next step.
enum ChannelLogic {
    /// Nil when the request does nothing by itself: it is queued, over, or waits for the user to go on.
    static func next(_ request: ChannelRequestRecord, _ tasks: [ChannelTaskRecord], moneyLimitUSD: Double) -> ChannelStep? {
        guard [.planning, .working, .answering, .waitingApproval].contains(request.status) else { return nil }
        let parts = tasks.filter { !$0.isAnswer }
        let hasResult = parts.contains { !$0.result.isEmpty }
        if let answer = tasks.first(where: \.isAnswer), answer.state.isFinal {
            return .finish(failure(of: answer, hasResult: hasResult))
        }
        if request.costUSD > 0, request.costUSD >= moneyLimitUSD { return .finish(.moneyLimit) }
        if request.workedSeconds >= ChannelLimits.workSeconds { return .finish(.timeLimit) }
        // Its step is counted already.
        if let waiting = tasks.first(where: { $0.state == .waitingApproval }) { return .run(taskID: waiting.id) }
        if request.steps >= ChannelLimits.steps { return .finish(.stepLimit) }
        if !request.hasPlan { return .plan }
        if request.cloudTokens < ChannelLimits.cloudTokens, let part = nextPart(parts) { return .run(taskID: part.id) }
        return parts.isEmpty || hasResult ? .answer : .finish(.noResult)
    }

    private static func failure(of answer: ChannelTaskRecord, hasResult: Bool) -> ChannelFailure? {
        if answer.state == .done { return nil }
        if hasResult { return .answerFailed }
        return answer.state == .skipped ? .botAway : .noResult
    }

    /// Parts on the same model run after each other, so a downloaded one loads once.
    private static func nextPart(_ parts: [ChannelTaskRecord]) -> ChannelTaskRecord? {
        let inOrder = parts.sorted { $0.position < $1.position }
        var models: [String?] = []
        for part in inOrder where !models.contains(part.modelRef) { models.append(part.modelRef) }
        for model in models {
            if let part = inOrder.first(where: { $0.modelRef == model && !$0.state.isFinal }) { return part }
        }
        return nil
    }
}
