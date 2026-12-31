import Foundation

/// A word of a tinyasr event. `join` means it is written without a space before it (Chinese, Japanese).
struct TinyASRWord: Decodable, Equatable, Sendable {
    var text: String
    var join: Bool?
}

/// One event of `tinyasr_session_push` / `_finish` (include/tinyasr.h). End-of-turn events carry nothing the app uses:
/// dictation ends on silence, the same for every engine.
private struct TinyASREvent: Decodable {
    var type: String
    var words: [TinyASRWord]?
    var open: [TinyASRWord]?
    var tail: [TinyASRWord]?
}

/// The text of a session: committed words are final, the rest is replaced by each partial.
struct TinyASRTranscript: Equatable, Sendable {
    private var committed: [TinyASRWord] = []
    private var pending: [TinyASRWord] = []

    var text: String { Self.join(committed + pending) }

    mutating func apply(_ json: String) throws {
        for event in try JSONDecoder().decode([TinyASREvent].self, from: Data(json.utf8)) {
            switch event.type {
            case "commit":
                committed += event.words ?? []
                pending = []
            case "replace":
                committed = event.words ?? []
                pending = []
            case "partial":
                pending = (event.open ?? []) + (event.tail ?? [])
            default:
                break
            }
        }
    }

    private static func join(_ words: [TinyASRWord]) -> String {
        words.reduce(into: "") { text, word in
            if !text.isEmpty, word.join != true { text += " " }
            text += word.text
        }
    }
}

enum TinyASRLanguages {
    /// The app's language for a model's code ("zh-Hans", "uz-Cyrl", "no-Bokmål").
    static func voiceLanguage(fromCode code: String) -> VoiceLanguage {
        switch code {
        case "no-Bokmål": VoiceLanguage("nb")
        case "no-Nynorsk": VoiceLanguage("nn")
        default: VoiceLanguage(code)
        }
    }

    /// The code to start a session with: the model's first code of the asked language, else of the first candidate it
    /// covers, else its first. tinyasr takes exactly one language and never guesses it.
    static func code(for language: VoiceLanguage?, candidates: [VoiceLanguage], codes: [String]) -> String? {
        for wanted in [language].compactMap({ $0 }) + candidates {
            if let code = codes.first(where: { voiceLanguage(fromCode: $0) == wanted }) { return code }
        }
        return codes.first
    }
}
