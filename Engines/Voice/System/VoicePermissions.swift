import AVFoundation
import Speech

@MainActor
enum VoicePermissions {
    enum Status: Equatable, Sendable {
        case notDetermined, granted, denied
    }

    static var microphone: Status {
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined: .notDetermined
        case .granted: .granted
        default: .denied
        }
    }

    static var speechRecognition: Status {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined: .notDetermined
        case .authorized: .granted
        default: .denied
        }
    }

    static func request() async throws {
        if microphone == .notDetermined { _ = await AVAudioApplication.requestRecordPermission() }
        guard microphone == .granted else { throw VoiceError.microphoneDenied }
        if speechRecognition == .notDetermined {
            await withCheckedContinuation { continuation in
                // iOS answers on a background queue. Without `@Sendable` the closure is main-actor code and traps there.
                SFSpeechRecognizer.requestAuthorization { @Sendable _ in continuation.resume() }
            }
        }
        guard speechRecognition == .granted else { throw VoiceError.speechRecognitionDenied }
    }
}
