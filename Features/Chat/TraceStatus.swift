import Foundation

enum TraceStatus: Equatable, Sendable {
    case running
    case awaitingApproval
    case done
    case failed
    case denied
    case cancelled

    var accessibilityText: String {
        switch self {
        case .running: String(localized: "Running")
        case .awaitingApproval: String(localized: "Waiting for your approval")
        case .done: String(localized: "Done")
        case .failed: String(localized: "Failed")
        case .denied: String(localized: "Not allowed")
        case .cancelled: String(localized: "Cancelled")
        }
    }

    var staysVisible: Bool { self == .failed || self == .denied }
}
