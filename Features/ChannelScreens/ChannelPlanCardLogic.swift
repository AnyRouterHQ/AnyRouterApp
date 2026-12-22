import Foundation

/// What the card of a request shows: who does what, how far it is, and why it stopped.
struct ChannelPlanCard: Equatable {
    enum Mark: CaseIterable {
        case waiting, working, needsYou, done, failed, leftOut, stopped

        var symbol: String {
            switch self {
            case .waiting: "circle"
            case .working: "circle.dotted"
            case .needsYou: "hand.raised"
            case .done: "checkmark.circle"
            case .failed: "exclamationmark.triangle"
            case .leftOut: "minus.circle"
            case .stopped: "stop.circle"
            }
        }
    }

    struct Row: Equatable, Identifiable {
        var id: String
        var botID: String
        /// The task whose work can be read. Nil when there is none yet.
        var taskID: String?
        var what: String
        /// Names the bot, so the row says the same without its face.
        var state: String
        var mark: Mark
    }

    var title: String
    var detail: String?
    var rows: [Row] = []
    /// The user can let it go on.
    var canGoOn = false
    /// A bot works right now.
    var isBusy = false
}

/// The words of the card. A model never writes them; only what a bot was asked comes from the plan.
struct ChannelPlanCardLogic {
    let request: ChannelRequestRecord
    /// In the order of the plan.
    let tasks: [ChannelTaskRecord]
    let leadID: String
    var moneyLimitUSD = ChannelConfig().moneyLimitUSD
    /// Nothing of the channel goes on, such as while it has no lead.
    let isPaused: Bool
    let name: (String) -> String
    /// Why the run of a task failed, when that is known.
    let reason: (ChannelTaskRecord) -> String?

    private var parts: [ChannelTaskRecord] { tasks.filter { !$0.isAnswer } }
    private var answerer: String { request.addresseeID ?? leadID }
    /// Nothing goes on by itself.
    private var isAtRest: Bool { isPaused || request.status.isFinal || request.status == .interrupted }

    // MARK: - Card

    var card: ChannelPlanCard {
        var card = heading
        card.rows = rows
        card.isBusy = !isAtRest && (request.status == .planning || card.rows.contains { $0.mark == .working })
        return card
    }

    private var heading: ChannelPlanCard {
        if isPaused, !request.status.isFinal, request.status != .interrupted {
            return ChannelPlanCard(title: "Paused", detail: "It goes on when the channel does.")
        }
        return switch request.status {
        case .queued: ChannelPlanCard(title: "Next", detail: "It starts when the work before it is done.")
        case .planning: ChannelPlanCard(title: "\(name(answerer)) is making a plan")
        case .waitingApproval: ChannelPlanCard(title: "Waits for you", detail: waiting)
        case .working, .answering: ChannelPlanCard(title: parts.isEmpty ? "Working" : "Plan", detail: parts.isEmpty ? nil : progress)
        case .interrupted:
            ChannelPlanCard(title: "Stopped when the app closed", detail: "Continue does only what is missing.", canGoOn: true)
        case .cancelled: ChannelPlanCard(title: "Stopped", detail: "What is done stays here.")
        case .done: ChannelPlanCard(title: "Done")
        case .failed: failed
        }
    }

    private var waiting: String? {
        tasks.first { $0.state == .waitingApproval }.map { "\(name($0.ownerID)) needs your answer." }
    }

    /// The answer is the last step.
    private var progress: String {
        let done = tasks.count(where: \.state.isFinal)
        return "Step \(min(done, parts.count) + 1) of \(parts.count + 1)"
    }

    private var failed: ChannelPlanCard {
        switch request.failure {
        case .moneyLimit:
            ChannelPlanCard(title: "Stopped at your limit", detail: "This request reached \(ChannelFormLogic.money(moneyLimitUSD)).")
        case .timeLimit:
            ChannelPlanCard(title: "Stopped", detail: "It took more than \(Int(ChannelLimits.workSeconds / 60)) minutes of work.")
        case .stepLimit: ChannelPlanCard(title: "Stopped", detail: "It took more than \(ChannelLimits.steps) steps.")
        case .botAway:
            ChannelPlanCard(title: "No answer", detail: request.away[answerer].map { Self.absence($0, of: name(answerer)) + "." })
        case .answerFailed, .noResult, nil: ChannelPlanCard(title: "No answer", detail: "None of the bots got a result.")
        }
    }

    // MARK: - Rows

    private var rows: [ChannelPlanCard.Row] {
        var rows = tasks.map(row)
        if !parts.isEmpty, !tasks.contains(where: \.isAnswer), !request.status.isFinal {
            rows.append(ChannelPlanCard.Row(
                id: "answer", botID: answerer, what: Self.writesAnswer, state: "\(name(answerer)) · \(isAtRest ? "Not started" : "Next")",
                mark: .waiting))
        }
        let shown = Set(tasks.map(\.ownerID))
        for (id, absence) in request.away.sorted(by: { $0.key < $1.key }) where !shown.contains(id) {
            rows.append(ChannelPlanCard.Row(
                id: "away-" + id, botID: id, what: "Left out", state: Self.absence(absence, of: name(id)), mark: .leftOut))
        }
        return rows
    }

    private static let writesAnswer = "Write the answer"

    private func row(_ task: ChannelTaskRecord) -> ChannelPlanCard.Row {
        let state = self.state(of: task)
        return ChannelPlanCard.Row(
            id: task.id, botID: task.ownerID, taskID: task.runID == nil ? nil : task.id,
            what: task.isAnswer ? Self.writesAnswer : task.instruction.isEmpty ? "Answer your message" : task.instruction,
            state: state.text, mark: state.mark)
    }

    private func state(of task: ChannelTaskRecord) -> (text: String, mark: ChannelPlanCard.Mark) {
        let name = name(task.ownerID)
        return switch task.state {
        case .planned: ("\(name) · \(isAtRest ? "Not started" : "Next")", .waiting)
        case .running: ("\(name) is \(task.isAnswer ? "writing" : "working")", .working)
        case .waitingApproval: ("\(name) needs your answer", .needsYou)
        case .done: ("\(name) · Done", .done)
        case .failed: ("\(name) stopped: \(reason(task) ?? "something went wrong")", .failed)
        case .skipped: (request.away[task.ownerID].map { Self.absence($0, of: name) } ?? "\(name) · Left out", .leftOut)
        case .cancelled: ("\(name) · \(task.runID == nil ? "Not started" : "Stopped")", .stopped)
        }
    }

    /// Out of time here is the limit of one task: work that iOS cuts is done again and not failed.
    static func reason(_ failure: AgentRunFailure) -> String {
        failure == .outOfTime
            ? "it took more than \(Int(ChannelLimits.taskSeconds / 60)) minutes" : AgentRunTextLogic.shortReason(failure)
    }

    static func absence(_ absence: ChannelAbsence, of name: String) -> String {
        switch absence {
        case .deleted: "\(name) was deleted"
        case .paused: "\(name) is paused"
        case .offline: "\(name) needs the internet"
        case .otherAccount: "\(name) belongs to another account"
        case .dailyLimit: "\(name) had all its runs for today"
        case .signedOut: "\(name) needs you to sign in"
        case .modelUnavailable: "The model of \(name) is not available"
        case .cloudNotAgreed: "\(name) needs your OK for the cloud"
        case .toolsUnavailable: "A tool of \(name) is not available"
        }
    }

    // MARK: - Under the answer

    /// The bots besides the author that a result came from, each once.
    var helpers: [String] {
        var seen: Set<String> = [answerer]
        return parts.filter { !$0.result.isEmpty }.map(\.ownerID).filter { seen.insert($0).inserted }
    }

    /// The one line that all the work is folded into. Nil when one bot did everything.
    var summary: String? {
        if let first = helpers.first { return helpers.count == 1 ? "\(name(first)) helped" : "\(helpers.count) bots helped" }
        let away = request.away.keys.sorted()
        guard let first = away.first else { return parts.isEmpty ? nil : "How it was made" }
        return away.count == 1 ? "\(name(first)) was left out" : "\(away.count) bots were left out"
    }

    /// What the user should know about an answer that is not what a plan would have given.
    var note: String? {
        switch request.failure {
        case .answerFailed: return "\(name(answerer)) could not write one answer. This is what each bot found."
        case .moneyLimit: return "Stopped at your limit of \(ChannelFormLogic.money(moneyLimitUSD)). This is what was done."
        case .timeLimit, .stepLimit: return "Stopped at a limit. This is what was done."
        case .botAway, .noResult, nil: break
        }
        guard !parts.isEmpty, parts.allSatisfy({ $0.askedByID == nil }) else { return nil }
        return "\(name(answerer)) could not make a plan, so everyone answered."
    }

    /// Time and money, for the page that says how an answer was made.
    var cost: String {
        let time = AgentRunTextLogic.duration(request.workedSeconds) + " of work."
        let limit = ChannelFormLogic.money(moneyLimitUSD)
        guard request.costUSD > 0 else { return request.cloudTokens == 0 ? time + " It cost nothing." : time }
        return time + " About \(ChannelFormLogic.money(request.costUSD)) of the \(limit) that you allow for one request."
    }
}
