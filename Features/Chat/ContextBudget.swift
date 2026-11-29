import Foundation

/// The room one model has for a request (agent v2 U18), in one place: its window, the tokens kept for the answer, and
/// the size at which a chat folds its older messages into a summary. A run's result clearing (`ChatStepPreparer`) and
/// a chat's compaction both read it.
struct ContextBudget: Equatable, Sendable {
    /// A device model compacts at this share of its window less the reserve: compaction helped small models only when it
    /// left room.
    static let deviceShare = 0.7
    /// A cloud model compacts at this share of its window, and never later than `cloudCap` tokens.
    static let cloudShare = 0.8
    static let cloudCap = 64_000

    let window: Int
    /// A device model also cuts each new result to what is left; a cloud model only clears old results.
    let onDevice: Bool
    /// Tokens kept for the answer (agent design 3.3): the request's most output tokens, else 700 on a window of 4,096 or
    /// less and 1,024 above it; never more than half the window.
    let reserve: Int

    init(window: Int, onDevice: Bool, maxOutput: Int? = nil) {
        self.window = window
        self.onDevice = onDevice
        var reserve = window > 4096 ? 1024 : 700
        if let maxOutput { reserve = maxOutput }
        self.reserve = min(reserve, window / 2)
    }

    /// What a request may hold: the window less the reserve.
    var limit: Int { window - reserve }

    /// A chat whose request reaches this many tokens is compacted before the reply.
    var trigger: Int {
        onDevice ? Int(Double(limit) * Self.deviceShare) : min(Int(Double(window) * Self.cloudShare), Self.cloudCap)
    }

    /// The budget of `model` for a request of at most `maxOutput` tokens. Nil when the model does not say its window.
    static func of(_ model: ModelDescriptor, maxOutput: Int? = nil) -> ContextBudget? {
        guard let window = CompactionLogic.window(for: model) else { return nil }
        return ContextBudget(window: window, onDevice: model.source != .anyrouter, maxOutput: maxOutput)
    }
}
