import Foundation

/// The part of Whisper the engine needs: a microphone that collects audio, and passes of the model over it. The
/// WhisperKit-backed one is the only file that imports WhisperKit; tests use a fake. Not Sendable on purpose: a backend
/// lives inside one task (the runner), is built there and never shared.
protocol WhisperBackend {
    func startRecording() throws
    var sampleCount: Int { get }
    var energy: [Float] { get }
    func samples() -> [Float]
    func stopRecording()
    func detectLanguage(in samples: [Float]) async throws -> String
    func transcribe(_ samples: [Float], language: String, from seconds: Float) async throws -> [WhisperSegment]
    func unload() async
}

typealias WhisperBackendLoader = @Sendable () async throws -> sending any WhisperBackend

struct WhisperAudioHooks: Sendable {
    var activate: @MainActor @Sendable () throws -> Void
    var deactivate: @MainActor @Sendable () -> Void

    static let silent = WhisperAudioHooks(activate: {}, deactivate: {})
}
