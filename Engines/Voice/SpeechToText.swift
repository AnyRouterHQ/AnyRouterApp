import Foundation

enum TranscriptEvent: Equatable, Sendable {
    case preparing(Double?)
    case level(Float)
    case language(VoiceLanguage)
    case partial(String)
    case final(String)
}

struct SpeechRequest: Equatable, Sendable {
    var language: VoiceLanguage?
    var candidates: [VoiceLanguage] = []
}

enum VoiceError: Error, Equatable, LocalizedError {
    case microphoneDenied
    case speechRecognitionDenied
    case languageUnavailable(VoiceLanguage)
    case audioFailed(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: "AnyRouter cannot use the microphone. Turn it on in Settings."
        case .speechRecognitionDenied: "AnyRouter cannot use speech recognition. Turn it on in Settings."
        case .languageUnavailable(let language): "\(language.name) is not available for voice on this device."
        case .audioFailed(let message): message
        }
    }
}

@MainActor
protocol SpeechToText: AnyObject {
    var id: String { get }
    func supports(_ language: VoiceLanguage) async -> Bool
    func start(_ request: SpeechRequest) -> AsyncThrowingStream<TranscriptEvent, Error>
    func finish() async
    func cancel()
}
