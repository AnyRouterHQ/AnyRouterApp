import Foundation

/// The Bots list: what each bot does or needs, in one line and as a face, and the order the bots stand in.
enum AgentListLogic {
    enum Status: Equatable {
        case waiting
        case running
        case paused
        case failed(AgentRunFailure)
        case next(Date)
        case idle

        /// Bots that need the user stand first, paused ones last.
        var rank: Int {
            switch self {
            case .waiting: 0
            case .running, .failed, .next, .idle: 1
            case .paused: 2
            }
        }

        var asksForAttention: Bool {
            switch self {
            case .waiting, .failed: true
            case .running, .paused, .next, .idle: false
            }
        }
    }

    struct Row: Equatable, Identifiable {
        var id: String
        var name: String
        var status: Status
        var line: String
        /// When the bot last did something, nil when it never did.
        var date: Date?
    }

    /// What matters most comes first: an answer the user owes, work going on, then why nothing happens.
    static func status(isPaused: Bool, isWaiting: Bool, lastRun: AgentInstanceRun?, nextDue: Date?) -> Status {
        if isWaiting { return .waiting }
        if lastRun?.status == .running { return .running }
        if isPaused { return .paused }
        // A failure without a code comes from a run this version cannot place.
        if let lastRun, lastRun.status == .failed { return .failed(lastRun.failure ?? .other) }
        return nextDue.map(Status.next) ?? .idle
    }

    /// Within a rank the latest news is on top. Bots without any keep their order.
    static func sorted(_ rows: [Row]) -> [Row] {
        func isBefore(_ first: Row, _ second: Row) -> Bool {
            if first.status.rank != second.status.rank { return first.status.rank < second.status.rank }
            guard let date = first.date else { return false }
            guard let other = second.date else { return true }
            return date > other
        }
        return rows.sorted(by: isBefore)
    }

    /// The one line of a row. `question` is what a waiting bot wants to do, `summary` what its last run said.
    static func line(
        _ status: Status, question: String?, summary: String?, goal: String, now: Date, calendar: Calendar = .current
    ) -> String {
        switch status {
        case .waiting: "Needs your OK" + (question.map { ": \($0)" } ?? "")
        case .running: "Working"
        case .paused: "Paused"
        case .failed(let failure): "Stopped: \(AgentRunTextLogic.shortReason(failure))"
        case .next, .idle: summary ?? (goal.isEmpty ? text(status, now: now, calendar: calendar) : goal)
        }
    }

    /// The state in words, on the bot's page.
    static func text(_ status: Status, now: Date, calendar: Calendar = .current) -> String {
        switch status {
        case .waiting: "Waits for your OK"
        case .running: "Working now"
        case .paused: "Paused. It won't run until you resume it."
        case .failed(let failure): "Last run stopped: \(AgentRunTextLogic.shortReason(failure))"
        case .next(let date): "Next: \(AgentScheduleTextLogic.next(date, now: now, calendar: calendar))"
        case .idle: "Runs when you ask"
        }
    }

    // MARK: - Face

    /// How far a reply that is being written has got.
    static func mood(ofReply text: String, steps: [ToolStep]) -> BotMood {
        if let last = steps.last, last.result == nil { return .working }
        return text.isEmpty ? .thinking : .talking
    }

    /// `reply` is the reply being written on this device now, in a run or in the chat. `isJustDone` holds for a moment.
    static func mood(_ status: Status, reply: BotMood?, isJustDone: Bool) -> BotMood {
        let now = reply ?? (isJustDone ? .done : nil)
        return switch status {
        case .waiting: .needsYou
        case .running: now ?? .working
        case .paused: now ?? .asleep
        case .failed: reply ?? .problem
        case .next, .idle: now ?? .idle
        }
    }

    /// What stopped the sync, and whether a tap can do something about it.
    struct SyncNote: Equatable {
        enum Fix: Equatable { case signIn, retry }

        var text: String
        var fix: Fix?
    }

    /// `mayRetry` is false while AnyRouter takes no more changes.
    static func syncNote(_ state: AgentSyncState, isOnline: Bool, mayRetry: Bool) -> SyncNote? {
        switch state {
        case .signedOut, .idle, .syncing: nil
        case .needsSignIn where !isOnline, .failed where !isOnline: SyncNote(text: "You're offline. Bots sync when you're back online.")
        case .needsSignIn: SyncNote(text: "Bots stopped syncing, because your sign-in has ended. They stay on this device.", fix: .signIn)
        case .failed(let message): SyncNote(text: "Bots could not be synced with AnyRouter. \(message)", fix: mayRetry ? .retry : nil)
        }
    }
}
