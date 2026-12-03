import Foundation

/// How the model picker names each kind in its kind control.
extension ModelKind {
    var label: String {
        switch self {
        case .chat: "Chat"
        case .embedding: "Embedding"
        case .rerank: "Rerank"
        case .decision: "Decision"
        case .image: "Image"
        case .speech: "Speech"
        case .transcription: "Transcription"
        case .other: "Other"
        }
    }

    var systemImage: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .embedding: "point.3.connected.trianglepath.dotted"
        case .rerank: "arrow.up.arrow.down"
        case .decision: "checkmark.circle"
        case .image: "photo"
        case .speech: "speaker.wave.2"
        case .transcription: "waveform"
        case .other: "questionmark.circle"
        }
    }
}
