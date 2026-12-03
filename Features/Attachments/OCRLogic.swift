import Foundation

enum OCRLogic {
    /// Vision's own name for Vietnamese is "vi-VT" (it is what `supportedRecognitionLanguages()` lists). "vi-VN" is the
    /// standard code, kept in case a later system uses it. Vision drops a code it does not know without saying so.
    static let vietnameseCodes = ["vi-VT", "vi-VN"]
    static let englishCodes = ["en-US"]

    static let noTextMessage = "No text found in the photo."

    /// Vietnamese (first, since its model is not the default), then English, each as Vision names it on this system.
    /// A language Vision does not list is left out; empty means "use Vision's default".
    static func languages(supported: [String]) -> [String] {
        let vietnamese = vietnameseCodes.first(where: supported.contains).map { [$0] } ?? []
        return vietnamese + englishCodes.filter { supported.contains($0) }
    }

    /// Document recognition names languages by code ("vi", "en"). Of the codes it lists, the positions to ask for: the
    /// first Vietnamese, then the first English. Empty means "use Vision's default".
    static func documentLanguageIndexes(codes: [String?]) -> [Int] {
        ["vi", "en"].compactMap { codes.firstIndex(of: $0) }
    }

    /// Several photos: one block each, with a blank line between.
    static func join(_ texts: [String]) -> String {
        texts.joined(separator: "\n\n")
    }
}
