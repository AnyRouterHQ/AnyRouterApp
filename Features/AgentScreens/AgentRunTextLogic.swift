import Foundation

/// The words of a run: its state, why it failed, and the facts on its page.
enum AgentRunTextLogic {
    struct State: Equatable {
        var title: String
        /// The symbol stands next to the title, so no state is told by color alone.
        var symbol: String
    }

    struct Field: Equatable, Identifiable {
        var label: String
        var value: String
        var id: String { label }
    }

    static func state(_ status: AgentInstanceRunStatus) -> State {
        switch status {
        case .running: State(title: "Running", symbol: "arrow.triangle.2.circlepath")
        case .waitingApproval: State(title: "Waiting for your approval", symbol: "hand.raised")
        case .done: State(title: "Done", symbol: "checkmark.circle")
        case .failed: State(title: "Failed", symbol: "exclamationmark.triangle")
        case .cancelled: State(title: "Stopped", symbol: "stop.circle")
        }
    }

    static let nothingNew = "Nothing new"

    /// The state in a row of a run list, where a scheduled run that found nothing says so.
    static func rowState(of run: AgentInstanceRun) -> State {
        run.isNothingNew && run.status == .done ? State(title: nothingNew, symbol: "moon.zzz") : state(run.status)
    }

    /// To follow "Failed: ".
    static func shortReason(_ failure: AgentRunFailure) -> String {
        switch failure {
        case .dailyLimit: "limit of runs for the day reached"
        case .toolRoundLimit: "limit of tool rounds reached"
        case .modelUnavailable: "model not available"
        case .offline: "no internet connection"
        case .signedOut: "not signed in to AnyRouter"
        case .noCredit: "no credit left"
        case .outOfTime: "iOS gave the app too little time"
        case .toolsUnavailable: "a tool was not available"
        case .other: "something went wrong"
        }
    }

    /// What happened and what to do about it.
    static func explanation(_ failure: AgentRunFailure) -> String {
        switch failure {
        case .dailyLimit: "The bot reached its limit of runs for one day. It can run again tomorrow, or you can raise the limit in Edit."
        case .toolRoundLimit: "The bot used tools as many times as one run allows. You can raise the limit in Edit, or make the goal smaller."
        case .modelUnavailable: "The bot's model was not available. Choose another one in Edit."
        case .offline: "The device had no internet connection."
        case .signedOut: "You were not signed in to AnyRouter. Sign in, or choose a model on this device."
        case .noCredit: "Your AnyRouter account had no credit left. Add credit, or choose a model on this device."
        case .outOfTime: "iOS stopped the app before the run was done. Open AnyRouter and keep it open while the bot works."
        case .toolsUnavailable: "A tool of the bot was not available. Check Settings, Tools, or change its tools in Edit."
        case .other: "Something went wrong. Open the chat to see how far it got."
        }
    }

    static func trigger(_ trigger: AgentRunTrigger) -> String {
        switch trigger {
        case .message: "Your message"
        case .manual: "Started by you"
        case .schedule: "Schedule"
        }
    }

    static func fields(
        of run: AgentInstanceRun, modelName: String?, locale: Locale = .current, timeZone: TimeZone = .current
    ) -> [Field] {
        var date = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
        date.timeZone = timeZone
        var fields = [
            Field(label: "Started", value: run.startedAt.formatted(date)),
            Field(label: "Started by", value: trigger(run.trigger)),
        ]
        func add(_ label: String, _ value: String?) {
            if let value { fields.append(Field(label: label, value: value)) }
        }
        add("Time taken", run.endedAt.map { duration($0.timeIntervalSince(run.startedAt), locale: locale) })
        add("Model", modelName)
        add("Ran on", run.deviceName)
        if run.toolCalls > 0 { add("Tool calls", run.toolCalls.formatted(.number.locale(locale))) }
        if run.inputTokens + run.outputTokens > 0 {
            add("Tokens in", run.inputTokens.formatted(.number.locale(locale)))
            add("Tokens out", run.outputTokens.formatted(.number.locale(locale)))
        }
        add("Cost", run.costUSD.map { $0.formatted(.currency(code: "USD").precision(.fractionLength(2...4)).locale(locale)) })
        return fields
    }

    static func duration(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let style = Duration.UnitsFormatStyle(
            allowedUnits: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)
        return Duration.seconds(max(seconds.rounded(), 0)).formatted(style.locale(locale))
    }
}
