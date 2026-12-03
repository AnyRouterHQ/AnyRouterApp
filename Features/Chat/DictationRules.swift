import Foundation

enum DictationPhase: Equatable, Sendable {
    case idle
    case preparing
    case listening
    case finishing
}

struct SilenceDetector: Equatable, Sendable {
    var speechLevel: Float = 0.25
    var silenceSeconds = 2.5
    var noSpeechSeconds = 8.0
    private var startedAt: TimeInterval?
    private var heardSpeech = false
    private var quietSince: TimeInterval?

    mutating func observe(level: Float, at time: TimeInterval) -> Bool {
        let start = startedAt ?? time
        startedAt = start
        if level >= speechLevel {
            heardSpeech = true
            quietSince = nil
            return false
        }
        guard heardSpeech else { return time - start >= noSpeechSeconds }
        let since = quietSince ?? time
        quietSince = since
        return time - since >= silenceSeconds
    }
}

enum DictationRules {
    static func merge(base: String, transcript: String) -> String {
        let spoken = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.isEmpty { return base }
        if base.isEmpty || base.last?.isWhitespace == true { return base + spoken }
        return base + " " + spoken
    }

    /// The first time, the reader sees what listening means before the system asks.
    static func needsExplanation(microphone: VoicePermissions.Status, speechRecognition: VoicePermissions.Status) -> Bool {
        microphone == .notDetermined || speechRecognition == .notDetermined
    }

    static func languageMenu(deviceLanguages: [String]) -> [VoiceLanguage] {
        var menu: [VoiceLanguage] = []
        for language in [VoiceLanguage.english, .vietnamese] + deviceLanguages.map(VoiceLanguage.init) where !menu.contains(language) {
            menu.append(language)
        }
        return menu
    }

    static func badgeTitle(forced: VoiceLanguage?, detected: VoiceLanguage?) -> String {
        (forced ?? detected)?.badge ?? "Auto"
    }

    static func statusText(_ phase: DictationPhase) -> String {
        switch phase {
        case .idle: ""
        case .preparing: "Getting ready…"
        case .listening: "Listening…"
        case .finishing: "Finishing…"
        }
    }
}
