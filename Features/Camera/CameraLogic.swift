import Foundation

/// What the system says about camera access. The controller maps AVFoundation onto this.
enum CameraAuthorization: Equatable { case notDetermined, authorized, denied, restricted }

/// What the camera screen may do: the authorization, or "no camera at all".
enum CameraPermission: Equatable { case notDetermined, authorized, denied, restricted, unavailable }

/// One photo taken in this visit.
struct CameraShot: Identifiable, Equatable {
    let id: UUID
    let data: Data
}

enum CameraLogic {
    static let captureFailedText = "The photo could not be taken. Try again."
    static let startFailedText = "The camera could not start. Close it and try again."
    static let flipFailedText = "The camera could not switch. Try again."

    /// No camera wins over any authorization: a Simulator or an iPad without one cannot be fixed in Settings.
    static func permission(_ authorization: CameraAuthorization, hasCamera: Bool) -> CameraPermission {
        guard hasCamera else { return .unavailable }
        switch authorization {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        }
    }

    static func canTakePhoto(permission: CameraPermission, shots: Int, limit: Int, isCapturing: Bool) -> Bool {
        permission == .authorized && shots < limit && !isCapturing
    }

    /// Appends while there is room. A full list comes back unchanged.
    static func adding(_ data: Data, to shots: [CameraShot], limit: Int, id: UUID) -> [CameraShot] {
        guard shots.count < limit else { return shots }
        return shots + [CameraShot(id: id, data: data)]
    }

    /// Retake: dropping a shot frees its slot.
    static func removing(_ id: UUID, from shots: [CameraShot]) -> [CameraShot] {
        shots.filter { $0.id != id }
    }

    static func useTitle(count: Int) -> String {
        switch count {
        case 0: return "Use photos"
        case 1: return "Use 1 photo"
        default: return "Use \(count) photos"
        }
    }

    /// Nil when there is nothing to explain (allowed, or not asked yet).
    static func message(for permission: CameraPermission) -> String? {
        switch permission {
        case .authorized, .notDetermined: return nil
        case .denied: return "Camera access is off. Allow it in Settings to take photos."
        case .restricted: return "The camera is restricted on this device."
        case .unavailable: return "This device has no camera. Add a photo instead."
        }
    }
}
