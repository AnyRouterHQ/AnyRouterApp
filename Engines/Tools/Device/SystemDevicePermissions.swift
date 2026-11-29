import AlarmKit
import Foundation

/// What iOS answers for each kind of device access. Only alarms have a tool so far; each other kind gets its answer
/// with its own tool (device tools D4 to D6) and reads as restricted until then.
struct SystemDevicePermissions: DevicePermissionSystem {
    func status(of permission: DevicePermission) -> DevicePermission.Status {
        switch permission {
        case .alarms: Self.status(AlarmManager.shared.authorizationState)
        case .calendar, .reminders, .contacts, .photos: .restricted
        }
    }

    func request(_ permission: DevicePermission) async -> DevicePermission.Status {
        switch permission {
        case .alarms:
            // A throw means iOS could not ask, for example when the app has no alarm usage string.
            guard let state = try? await AlarmManager.shared.requestAuthorization() else { return .restricted }
            return Self.status(state)
        case .calendar, .reminders, .contacts, .photos:
            return .restricted
        }
    }

    private static func status(_ state: AlarmManager.AuthorizationState) -> DevicePermission.Status {
        switch state {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        @unknown default: .restricted
        }
    }
}
