import Foundation

/// When a chat asks its model to get ready (agent v2 U15). Only Apple's on-device model has anything to warm: a cloud
/// model has nothing on the device to load, and a local model is loaded by its own engine.
struct PrewarmGate: Sendable {
    /// The chat that was asked since a reply last ended.
    private var warmed: UUID?

    static func warms(_ model: ModelDescriptor) -> Bool {
        model.source == .apple && model.id == AppleFoundationEngine.modelID
    }

    /// Whether the composer's focus on `chat` should prewarm `model`: once for a chat, until a reply uses the model again.
    mutating func shouldPrewarm(_ model: ModelDescriptor, chat: UUID) -> Bool {
        guard Self.warms(model) else {
            warmed = nil
            return false
        }
        guard warmed != chat else { return false }
        warmed = chat
        return true
    }

    /// A reply ended: the next focus warms the model again, now for the session that reply kept.
    mutating func replyEnded() {
        warmed = nil
    }
}
