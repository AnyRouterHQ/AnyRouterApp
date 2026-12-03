import Foundation

struct PrewarmGate: Sendable {
    private var warmed: UUID?

    static func warms(_ model: ModelDescriptor) -> Bool {
        model.source == .apple && model.id == AppleFoundationEngine.modelID
    }

    mutating func shouldPrewarm(_ model: ModelDescriptor, chat: UUID) -> Bool {
        guard Self.warms(model) else {
            warmed = nil
            return false
        }
        guard warmed != chat else { return false }
        warmed = chat
        return true
    }

    mutating func replyEnded() {
        warmed = nil
    }
}
