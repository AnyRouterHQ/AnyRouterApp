import Foundation
import NaturalLanguage

struct VoiceLanguage: Hashable, Sendable, Codable, Comparable {
    let code: String

    init(_ tag: String) {
        code = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { String($0).lowercased() } ?? ""
    }

    init(from decoder: Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(code)
    }

    static let english = VoiceLanguage("en")
    static let vietnamese = VoiceLanguage("vi")

    static func < (lhs: VoiceLanguage, rhs: VoiceLanguage) -> Bool { lhs.code < rhs.code }

    var locale: Locale { Locale(identifier: code) }

    var name: String {
        guard let name = Locale.current.localizedString(forLanguageCode: code) else { return code }
        return name.localizedCapitalized
    }

    var badge: String { code.uppercased() }

    static var device: VoiceLanguage { VoiceLanguage(Locale.preferredLanguages.first ?? "en") }
}

enum VoiceLanguageDetector {
    static func hypotheses(_ text: String, limit: Int = 4) -> [VoiceLanguage: Double] {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        var result: [VoiceLanguage: Double] = [:]
        for (language, probability) in recognizer.languageHypotheses(withMaximum: limit) {
            result[VoiceLanguage(language.rawValue), default: 0] += probability
        }
        return result
    }

    /// The language when the recognizer is sure enough, else nil. Short text is often a guess; the caller keeps the language of the previous sentence.
    static func dominant(_ text: String, minimumConfidence: Double = 0.6) -> VoiceLanguage? {
        hypotheses(text, limit: 1).first { $0.value >= minimumConfidence }?.key
    }
}
