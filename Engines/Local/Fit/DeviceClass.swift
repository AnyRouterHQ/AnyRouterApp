import Foundation

enum DeviceClass: Int, Sendable, CaseIterable {
    case gb4 = 4, gb6 = 6, gb8 = 8, gb12 = 12, gb16 = 16, gb24 = 24, gb32 = 32, gb48 = 48, gb64 = 64

    /// The class of a device by the RAM the system reports, which is a little under the nominal size.
    static func nearest(physicalBytes: Int64) -> DeviceClass {
        switch physicalBytes {
        case ..<5_000_000_000: .gb4
        case ..<7_000_000_000: .gb6
        case ..<10_000_000_000: .gb8
        case ..<14_000_000_000: .gb12
        case ..<20_000_000_000: .gb16
        case ..<28_000_000_000: .gb24
        case ..<40_000_000_000: .gb32
        case ..<56_000_000_000: .gb48
        default: .gb64
        }
    }
}
