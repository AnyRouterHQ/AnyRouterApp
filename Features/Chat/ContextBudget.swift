import Foundation

struct ContextBudget: Equatable, Sendable {
    /// A device model compacts at this share of its window less the reserve: compaction helped small models only when it
    /// left room.
    static let deviceShare = 0.7
    static let cloudShare = 0.8
    static let cloudCap = 64_000

    let window: Int
    let onDevice: Bool
    let reserve: Int

    init(window: Int, onDevice: Bool, maxOutput: Int? = nil) {
        self.window = window
        self.onDevice = onDevice
        var reserve = window > 4096 ? 1024 : 700
        if let maxOutput { reserve = maxOutput }
        self.reserve = min(reserve, window / 2)
    }

    var limit: Int { window - reserve }

    var trigger: Int {
        onDevice ? Int(Double(limit) * Self.deviceShare) : min(Int(Double(window) * Self.cloudShare), Self.cloudCap)
    }

    static func of(_ model: ModelDescriptor, maxOutput: Int? = nil) -> ContextBudget? {
        guard let window = CompactionLogic.window(for: model) else { return nil }
        return ContextBudget(window: window, onDevice: model.source != .anyrouter, maxOutput: maxOutput)
    }
}
