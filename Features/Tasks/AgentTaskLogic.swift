import Foundation

enum AgentTaskState: Equatable, Sendable {
    case working, needsApproval, needsInput, review
    /// The user ended it.
    case stopped
    /// iOS or a closed app ended it. The user can go on with it.
    case appClosed
    case failed, done
}

enum AgentTaskGroup: String, CaseIterable, Sendable {
    case review, needsYou, running, done

    var title: String {
        switch self {
        case .review: "Ready for review"
        case .needsYou: "Needs input"
        case .running: "Working"
        case .done: "Resolved"
        }
    }

    /// The two groups the user has to act on, and what the badge of Tasks counts.
    var needsAttention: Bool { self == .review || self == .needsYou }
}

/// What the state of a task is read from: its newest reply, and the run that wrote it.
struct AgentTaskFacts: Equatable, Sendable {
    /// The reply is being written on this device now.
    var isLive = false
    /// The reply waits for the user to allow a call.
    var isWaiting = false
    var run: AgentInstanceRunStatus?
    var failure: AgentRunFailure?
    /// The reply ended well. It stands for a run that is not kept any more.
    var isAnswered = false
    /// The app closed while the reply was being written.
    var wasInterrupted = false
    /// Only a flag that the newest reply has set.
    var flag: AgentTaskFlag?
}

/// A row of Tasks: a task, or a run in a bot's own chat.
struct AgentTaskItem: Equatable, Identifiable, Sendable {
    enum Target: Hashable, Sendable {
        case task(String)
        /// A run has no page here. Its chat has the work.
        case chat(agentID: String)
    }

    /// Something that the task made.
    struct Made: Equatable, Sendable {
        var artifactID: UUID
        var title: String
        var kind: String
        var symbol: String
    }

    var id: String
    var target: Target
    var agentID: String
    var botName: String
    var title: String
    var state: AgentTaskState
    var steps: [AgentTaskStep] = []
    /// What the bot asks, why the task failed, or the start of its answer.
    var detail: String?
    var date: Date
    /// Newest first.
    var made: [Made] = []
    /// The run waits on another device of the user, so nothing can be answered here.
    var isElsewhere = false

    var group: AgentTaskGroup { isElsewhere ? .running : AgentTaskLogic.group(state) }
}

enum AgentTaskLogic {
    static let titleLength = 80
    static let stepLength = 100
    static let questionLength = 300
    static let mostSteps = 8
    /// A bot that starts many tasks with one reply has misread its user, or a page talked it into it.
    static let startsPerReply = 3
    static let shownInNote = 5
    /// Updates that a run may send beside its tool rounds: one for each step and a few more, so it cannot go on forever.
    static let freeUpdates = 12

    // MARK: - State

    static func state(_ facts: AgentTaskFacts) -> AgentTaskState {
        if facts.isWaiting { return .needsApproval }
        if facts.isLive { return .working }
        if facts.run != .done, facts.run != .cancelled, facts.failure == .outOfTime || facts.wasInterrupted { return .appClosed }
        switch facts.run ?? (facts.isAnswered ? .done : nil) {
        // Its reply is not written any more and does not wait, so it was given up.
        case .cancelled, .waitingApproval, .running, nil: return .stopped
        case .failed: return .failed
        case .done:
            switch facts.flag {
            case .question: return .needsInput
            case .review: return .review
            case nil: return .done
            }
        }
    }

    static func group(_ state: AgentTaskState) -> AgentTaskGroup {
        switch state {
        case .review: .review
        case .needsApproval, .needsInput, .appClosed: .needsYou
        case .working: .running
        case .stopped, .failed, .done: .done
        }
    }

    /// Only a task whose work ended before its result was there goes on with Continue.
    static func canContinue(_ state: AgentTaskState) -> Bool {
        switch state {
        case .stopped, .appClosed, .failed: true
        case .working, .needsApproval, .needsInput, .review, .done: false
        }
    }

    static func canStop(_ state: AgentTaskState) -> Bool { state == .working || state == .needsApproval }

    // MARK: - Words

    static func title(_ state: AgentTaskState) -> String {
        switch state {
        case .working: "Working"
        case .needsApproval: "Needs your OK"
        case .needsInput: "Needs input"
        case .review: "Ready for review"
        case .stopped: "Stopped"
        case .appClosed: "Stopped when the app closed"
        case .failed: "Failed"
        case .done: "Done"
        }
    }

    /// In the ring, so the state is never told by color alone.
    static func symbol(_ state: AgentTaskState) -> String {
        switch state {
        case .working: "ellipsis"
        case .needsApproval: "hand.raised"
        case .needsInput: "questionmark"
        case .review: "eye"
        case .stopped, .appClosed: "stop.fill"
        case .failed: "exclamationmark"
        case .done: "checkmark"
        }
    }

    /// The state in words and what comes next.
    static func line(_ item: AgentTaskItem) -> String {
        if item.isElsewhere { return "Waits on another device" }
        let next = item.state == .working ? item.steps.first(where: { !$0.isDone })?.title : item.detail
        guard let next, !next.isEmpty else { return title(item.state) }
        return "\(title(item.state)) · \(next.split(whereSeparator: \.isNewline).joined(separator: " "))"
    }

    /// Nil without steps: the bot has not said how much there is to do.
    static func progress(_ steps: [AgentTaskStep]) -> String? {
        steps.isEmpty ? nil : "\(steps.count(where: \.isDone)) of \(steps.count) steps done"
    }

    /// How full the ring is, from 0 to 1.
    static func fraction(_ state: AgentTaskState, steps: [AgentTaskStep]) -> Double {
        if state == .done { return 1 }
        return steps.isEmpty ? 0 : Double(steps.count(where: \.isDone)) / Double(steps.count)
    }

    static func more(_ made: [AgentTaskItem.Made]) -> String? { made.count > 1 ? "\(made.count - 1) more" : nil }

    static func age(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if now.timeIntervalSince(date) < 60 { return "Now" }
        if calendar.isDate(date, inSameDayAs: now) {
            let style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 1)
            return Duration.seconds(now.timeIntervalSince(date)).formatted(style.locale(locale))
        }
        return ThreadListLogic.dateLabel(date, now: now, calendar: calendar)
    }

    // MARK: - List

    struct Section: Equatable, Identifiable, Sendable {
        var group: AgentTaskGroup
        var items: [AgentTaskItem]
        var id: String { group.rawValue }
    }

    /// Groups with something in them, newest first in each. Nil shows every bot.
    static func sections(_ items: [AgentTaskItem], of agentID: String? = nil) -> [Section] {
        let shown = items.filter { agentID == nil || $0.agentID == agentID }.sorted { $0.date > $1.date }
        return AgentTaskGroup.allCases.compactMap { group in
            let members = shown.filter { $0.group == group }
            return members.isEmpty ? nil : Section(group: group, items: members)
        }
    }

    /// Today is what still goes on or waits for the user, whenever it began, and what ended today. A question from
    /// yesterday counts in the badge, so the list has to show it.
    static func isForToday(_ item: AgentTaskItem, now: Date, calendar: Calendar = .current) -> Bool {
        item.group != .done || calendar.isDate(item.date, inSameDayAs: now)
    }

    static func title(ofTask text: String) -> String {
        AgentLimits.clip(ThreadListLogic.title(fromFirstMessage: text), to: titleLength)
    }

    static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// In the field of a task.
    static func prompt(_ state: AgentTaskState, botName: String) -> String {
        switch state {
        case .needsInput: "Answer \(botName)"
        case .review: "Ask for changes"
        default: "Message \(botName)"
        }
    }

    /// The bot that the next task is for: the one the user picked, else the first one that may work.
    @MainActor
    static func bot(for chosen: String?, among bots: [AgentInstanceRecord]) -> AgentInstanceRecord? {
        bots.first { $0.id == chosen } ?? bots.first { $0.status == .active } ?? bots.first
    }

    // MARK: - What the bot reads

    static let startName = "start_task"
    static let updateName = "task_update"

    static let continuePrompt = "Go on with the task. Check what is done, do only what is missing, and finish it."

    /// Follows the bot's own instructions in the chat of a task.
    static let instructions = """
        This chat is one task that you do on your own while the user does other things. \
        First call \(updateName) with 2 to 6 short steps, and again with all steps each time one is done. \
        Take each clear next step until the task is done. \
        When only the user can decide, call it with one question and end your reply. \
        When the user should look at the result, call it with review. End with the result and what is not done.
        """

    static let noteHeading = "Your tasks, which go on in chats of their own. This is how they are now, so answer from it when the user asks how one is going:"

    /// The state of the tasks in front of a question in the bot's chat. The titles and the steps are the bot's words and may come
    /// from a page (`OutsideText`).
    static func note(_ items: [AgentTaskItem]) -> String? {
        guard !items.isEmpty else { return nil }
        let lines = items.prefix(shownInNote).map { item in
            let parts = [line(item), progress(item.steps)].compactMap { $0 }
            return AgentMemoryLogic.line("“\(item.title)”: \(parts.joined(separator: ", "))")
        }
        return ([noteHeading] + lines).joined(separator: "\n")
    }

    // MARK: - What the bot says

    struct Update: Equatable, Sendable {
        /// Nil leaves the steps as they are.
        var steps: [AgentTaskStep]?
        var flag: AgentTaskFlag?
        var question: String?
    }

    static func update(from arguments: JSONValue) throws -> Update {
        var update = Update()
        if let steps = arguments["steps"]?.array {
            guard steps.count <= mostSteps else { throw BuiltInToolError("Use at most \(mostSteps) steps.") }
            update.steps = try steps.map { step in
                guard let title = clean(step["title"], to: stepLength) else { throw BuiltInToolError("Each step needs a title.") }
                return AgentTaskStep(title: title, isDone: step["done"]?.bool == true)
            }
        }
        if let question = clean(arguments["question"], to: questionLength) {
            (update.flag, update.question) = (.question, question)
        } else if arguments["review"]?.bool == true {
            update.flag = .review
        }
        guard update != Update() else { throw BuiltInToolError("Give steps, a question or review.") }
        return update
    }

    /// One line, or nil when there is no text.
    static func clean(_ value: JSONValue?, to limit: Int) -> String? {
        let words = value?.string?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.flatMap { $0.isEmpty ? nil : AgentLimits.clip($0, to: limit) }
    }
}
