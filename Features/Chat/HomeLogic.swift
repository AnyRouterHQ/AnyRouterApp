import Foundation

extension ModelDescriptor {
    /// Whether the Thinking switch changes how the model answers. Not whether it can reason: some always do, and Apple's
    /// models take no such setting here.
    var supportsThinking: Bool { cloud?.thinkingEffort != nil || LocalThinking.hasSwitch(self) }
}

enum HomeLogic {
    static let greeting = "What can I help with?"
    static let noModelSubtitle = "Choose a model to start"

    static func subtitle(for model: ModelDescriptor?) -> String {
        guard let model else { return noModelSubtitle }
        switch model.source {
        case .anyrouter:
            return model.id.hasSuffix("/auto") ? "Using AnyRouter · picks the best model" : "Using AnyRouter"
        case .apple: return "Using Apple Intelligence · on device"
        case .gguf, .mlx: return "Runs on this device"
        }
    }
}
