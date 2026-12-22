import Foundation

/// The Agents list: one status line for each agent, and the section it stands in.
enum AgentListLogic {
    enum Status: Equatable {
        case waiting
        case running
        case paused
        case failed(AgentRunFailure)
        case next(Date)
        case idle
    }

    enum Group: CaseIterable, Identifiable {
        case waiting, active, paused

        var id: Self { self }

        var title: String {
            switch self {
            case .waiting: "Needs You"
            case .active: "Active"
            case .paused: "Paused"
            }
        }
    }

    struct Row: Equatable, Identifiable {
        var id: String
        var name: String
        var icon: String?
        var isPaused: Bool
        var status: Status

        var group: Group { status == .waiting ? .waiting : isPaused ? .paused : .active }
    }

    struct Section: Equatable, Identifiable {
        var group: Group
        var rows: [Row]
        var id: Group { group }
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

    /// Sections without agents are left out. The agents keep their order.
    static func sections(_ rows: [Row]) -> [Section] {
        Group.allCases.compactMap { group in
            let own = rows.filter { $0.group == group }
            return own.isEmpty ? nil : Section(group: group, rows: own)
        }
    }

    static func text(_ status: Status, now: Date, calendar: Calendar = .current) -> String {
        switch status {
        case .waiting: "Waiting for your approval"
        case .running: "Running now"
        case .paused: "Paused. It won't run until you resume it."
        case .failed(let failure): "Last run failed: \(AgentRunTextLogic.shortReason(failure))"
        case .next(let date): "Next: \(AgentScheduleTextLogic.next(date, now: now, calendar: calendar))"
        case .idle: "No runs planned"
        }
    }

    /// The states that ask for attention carry a symbol. The rest is plain text.
    static func symbol(_ status: Status) -> String? {
        switch status {
        case .waiting: AgentRunTextLogic.state(.waitingApproval).symbol
        case .running: AgentRunTextLogic.state(.running).symbol
        case .failed: AgentRunTextLogic.state(.failed).symbol
        case .paused, .next, .idle: nil
        }
    }

    static func syncNote(_ state: AgentSyncState) -> String? {
        if case .failed(let message) = state { "Agents could not be synced with AnyRouter. \(message)" } else { nil }
    }
}
