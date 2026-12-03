import Foundation

enum CameraPermission: Equatable { case notDetermined, authorized, denied, restricted, unavailable }

struct CameraShot: Identifiable, Equatable {
    let id: UUID
    let data: Data
}

/// The four corners of a page the camera sees, as fractions of the preview (0 to 1 from its top left corner).
struct CameraPage: Equatable, Sendable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }
}

/// The page that is being held still, and since when.
struct PageSteadiness: Equatable, Sendable {
    var anchor: CameraPage?
    var since: TimeInterval = 0
}

enum CameraLogic {
    static let captureFailedText = "The photo could not be taken. Try again."
    static let startFailedText = "The camera could not start. Close it and try again."
    static let flipFailedText = "The camera could not switch. Try again."

    /// How long a page must stay put before its photo is taken without a tap.
    static let steadySeconds: TimeInterval = 1
    /// How far a corner may move, as a fraction of the preview, and still count as held still: a hand is never at rest.
    static let steadyDrift = 0.03
    /// A page smaller than this share of the preview is too far away to read.
    static let minPageArea = 0.12
    /// Seconds between two frames that are searched for a page.
    static let pageReadInterval = 0.12
    static let pageHint = "Hold the Page Still"

    /// The share of the preview the page covers.
    static func area(of page: CameraPage) -> Double {
        let points = page.corners
        var sum = 0.0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += Double(points[index].x * next.y - next.x * points[index].y)
        }
        return abs(sum) / 2
    }

    /// The largest move of one corner between two sightings.
    static func drift(from old: CameraPage, to new: CameraPage) -> Double {
        zip(old.corners, new.corners).reduce(0.0) { far, pair in
            max(far, Double(hypot(pair.0.x - pair.1.x, pair.0.y - pair.1.y)))
        }
    }

    /// One frame of the page watch. The clock starts when a large enough page appears, starts again when it moves or
    /// is lost, and after `steadySeconds` at rest the photo is due. The state is then empty, so one rest is one photo.
    static func steadiness(
        _ state: PageSteadiness, seeing page: CameraPage?, at time: TimeInterval
    ) -> (state: PageSteadiness, capture: Bool) {
        guard let page, area(of: page) >= minPageArea else { return (PageSteadiness(), false) }
        guard let anchor = state.anchor, drift(from: anchor, to: page) <= steadyDrift else {
            return (PageSteadiness(anchor: page, since: time), false)
        }
        guard time - state.since >= steadySeconds else { return (state, false) }
        return (PageSteadiness(), true)
    }

    static func canTakePhoto(permission: CameraPermission, shots: Int, limit: Int, isCapturing: Bool) -> Bool {
        permission == .authorized && shots < limit && !isCapturing
    }

    static func adding(_ data: Data, to shots: [CameraShot], limit: Int, id: UUID) -> [CameraShot] {
        guard shots.count < limit else { return shots }
        return shots + [CameraShot(id: id, data: data)]
    }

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

    static func message(for permission: CameraPermission) -> String? {
        switch permission {
        case .authorized, .notDetermined: return nil
        case .denied: return "Camera access is off. Allow it in Settings to take photos."
        case .restricted: return "The camera is restricted on this device."
        case .unavailable: return "This device has no camera. Add a photo instead."
        }
    }
}
