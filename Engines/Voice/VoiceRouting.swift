import Foundation

enum VoiceChoice: Equatable, Sendable {
    enum FallbackReason: Equatable, Sendable {
        case notInstalled
        case languageNotCovered(VoiceLanguage)
        case weakForLanguage(VoiceLanguage)
        case cannotDetectLanguage
    }

    case system(FallbackReason?)
    case model(VoiceModel)
}

enum VoiceRouting {
    /// `language` is nil for dictation that has not found the language yet. `selectedID` is nil or "system" for the System engine.
    static func choose(
        kind: VoiceModelKind, language: VoiceLanguage?, selectedID: String?, installed: Set<String>, catalog: [VoiceModel]
    ) -> VoiceChoice {
        guard let selectedID, let model = catalog.first(where: { $0.id == selectedID && $0.kind == kind }) else {
            return .system(nil)
        }
        guard installed.contains(model.id) else { return .system(.notInstalled) }
        guard let language else {
            // tinyasr never guesses the language; its engine takes one from the request's candidates.
            return model.detectsLanguage || model.engine == .tinyASR ? .model(model) : .system(.cannotDetectLanguage)
        }
        guard model.supports(language) else { return .system(.languageNotCovered(language)) }
        guard !model.isWeak(for: language) else { return .system(.weakForLanguage(language)) }
        return .model(model)
    }

    static func handedToSystem(_ model: VoiceModel, wanted: [VoiceLanguage]) -> [VoiceLanguage] {
        wanted.filter { !model.supports($0) || model.isWeak(for: $0) }
    }

    static func candidates(lastUsed: VoiceLanguage?, deviceLanguages: [String], limit: Int = 2) -> [VoiceLanguage] {
        var seen: [VoiceLanguage] = []
        for language in [lastUsed].compactMap({ $0 }) + deviceLanguages.map(VoiceLanguage.init) + [.english] where !seen.contains(language) {
            seen.append(language)
        }
        return Array(seen.prefix(limit))
    }
}

enum VoiceSamples {
    private static let sentences: [String: String] = [
        "en": "This is how your replies will sound.",
        "vi": "Đây là giọng đọc câu trả lời của bạn.",
        "es": "Así sonarán tus respuestas.",
        "fr": "Voici comment vos réponses seront lues.",
        "de": "So klingen deine Antworten.",
        "it": "Ecco come suoneranno le tue risposte.",
        "pt": "É assim que as suas respostas vão soar.",
        "ja": "これがあなたの返信の声です。",
        "zh": "这就是你的回复听起来的样子。",
        "ko": "이것이 답변의 목소리입니다.",
    ]

    static func sentence(for language: VoiceLanguage) -> String {
        sentences[language.code] ?? sentences["en", default: ""]
    }
}
