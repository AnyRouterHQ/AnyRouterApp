import Foundation

enum OCRLogic {
    /// Vision's own name for Vietnamese is "vi-VT" (it is what `supportedRecognitionLanguages()` lists). "vi-VN" is the
    /// standard code, kept in case a later system uses it. Vision drops a code it does not know without saying so.
    static let vietnameseCodes = ["vi-VT", "vi-VN"]
    static let englishCodes = ["en-US"]

    static let noTextMessage = "No text found in the photo."

    static func languages(supported: [String]) -> [String] {
        let vietnamese = vietnameseCodes.first(where: supported.contains).map { [$0] } ?? []
        return vietnamese + englishCodes.filter { supported.contains($0) }
    }

    static func documentLanguageIndexes(codes: [String?]) -> [Int] {
        ["vi", "en"].compactMap { codes.firstIndex(of: $0) }
    }

    static func join(_ texts: [String]) -> String {
        texts.joined(separator: "\n\n")
    }
}
