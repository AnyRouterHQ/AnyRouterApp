import Foundation

enum NewChatDelay: String, CaseIterable, Identifiable, Sendable {
    case immediately, oneMinute, fiveMinutes, fifteenMinutes, oneHour, never

    var id: String { rawValue }

    static let standard = NewChatDelay.never

    var title: String {
        switch self {
        case .immediately: "Immediately"
        case .oneMinute: "1 minute"
        case .fiveMinutes: "5 minutes"
        case .fifteenMinutes: "15 minutes"
        case .oneHour: "1 hour"
        case .never: "Never"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .immediately: 0
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .fifteenMinutes: 900
        case .oneHour: 3600
        case .never: nil
        }
    }
}

enum ResumeDecision: Equatable, Sendable {
    case resume
    case fresh
    case everything
}

enum ResumeLogic {
    /// A break this long is a new visit, which starts on Everything.
    static let newVisit: TimeInterval = 3600

    /// What to show when the app becomes active again. A new chat starts once the app has been away for the whole
    /// delay the user chose (exactly 60 seconds counts for "1 minute"), and without one an hour away leads to Everything.
    /// A reply that is still streaming always stays on screen; no recorded time (first launch) or a clock that went
    /// backwards keeps the conversation.
    static func decide(backgroundedAt: Date?, now: Date, delay: NewChatDelay, isStreaming: Bool) -> ResumeDecision {
        guard !isStreaming, let backgroundedAt else { return .resume }
        let away = now.timeIntervalSince(backgroundedAt)
        guard away >= 0 else { return .resume }
        if let limit = delay.seconds, away >= limit { return .fresh }
        return away >= newVisit ? .everything : .resume
    }
}
