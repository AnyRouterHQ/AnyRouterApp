import Foundation

/// A kind of input or output a model takes, as the catalog names it. A string wrapper, so a value the app does not
/// know yet still decodes.
struct Modality: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    init(rawValue: String) { self.rawValue = rawValue }

    static let text = Modality(rawValue: "text"), image = Modality(rawValue: "image"), audio = Modality(rawValue: "audio")
    static let video = Modality(rawValue: "video"), file = Modality(rawValue: "file")
}
