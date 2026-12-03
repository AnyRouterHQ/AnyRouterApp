import Foundation

@MainActor
protocol TextToSpeech: AnyObject {
    var id: String { get }
    func supports(_ language: VoiceLanguage) async -> Bool
    func speak(_ text: String, language: VoiceLanguage) async throws
    func stop()
}
