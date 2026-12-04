import AlarmKit
import Foundation
import Photos

/// What iOS answers for each kind of device access. Alarms and photos ask iOS; the files tool reads only the app's own
/// workspace, where iOS has no setting, so its status is never settled and a card asks before every search. The other
/// kinds get their answer with their own tool (device tools D6 and later) and read as restricted until then.
struct SystemDevicePermissions: DevicePermissionSystem {
    func status(of permission: DevicePermission) -> DevicePermission.Status {
        switch permission {
        case .alarms: Self.status(AlarmManager.shared.authorizationState)
        case .photos: Self.status(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        case .files: .notDetermined
        case .calendar, .reminders, .contacts: .restricted
        }
    }

    func request(_ permission: DevicePermission) async -> DevicePermission.Status {
        switch permission {
        case .alarms:
            // A throw means iOS could not ask, for example when the app has no alarm usage string.
            guard let state = try? await AlarmManager.shared.requestAuthorization() else { return .restricted }
            return Self.status(state)
        case .photos:
            return Self.status(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        case .files:
            return .granted
        case .calendar, .reminders, .contacts:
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

    /// Limited access still lets the tool read the photos the user chose.
    private static func status(_ state: PHAuthorizationStatus) -> DevicePermission.Status {
        switch state {
        case .authorized, .limited: .granted
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .restricted
        }
    }
}
