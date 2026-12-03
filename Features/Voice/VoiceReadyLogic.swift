import Foundation

enum VoiceReadyLogic {
    enum Permission: Equatable, Sendable {
        case notDetermined
        case granted
        case denied
    }

    enum Announcement: Equatable, Sendable {
        case banner
        case notification
        case nothing
    }

    static let title = "Voice Mode is ready"

    static func announcement(appIsActive: Bool, permission: Permission) -> Announcement {
        if appIsActive { return .banner }
        return permission == .granted ? .notification : .nothing
    }

    /// Ask when the person taps Download (the app is in front then), and only once: never when they already answered.
    static func shouldAsk(_ permission: Permission) -> Bool { permission == .notDetermined }

    static func notificationBody(modelTitle: String?) -> String {
        guard let modelTitle else { return "Tap to start." }
        return "\(modelTitle) is on your phone. Tap to start."
    }
}
