import Foundation

/// The first words in the chat of a bot: who it is, what it was asked to do and when. They are drawn and not stored, so
/// they never go to a model as something it said, and they follow a bot that is changed.
enum BotHelloLogic {
    static func greeting(name: String) -> String { "Hi, I'm \(name)." }

    static func task(goal: String) -> String? { goal.isEmpty ? nil : "You asked me: “\(goal)”" }

    static func plan(_ status: AgentListLogic.Status, now: Date, calendar: Calendar = .current) -> String {
        switch status {
        case .next(let date): "My next run is \(AgentScheduleTextLogic.next(date, now: now, calendar: calendar)). You can also write to me at any time."
        case .paused: "I'm paused, so I don't run by myself. You can still write to me."
        case .waiting, .running, .failed, .idle: "I work when you write to me or tap Run Now on my page."
        }
    }
}
