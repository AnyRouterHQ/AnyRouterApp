import Foundation

extension ModelDescriptor {
    /// Whether the Thinking switch changes how the model answers. Not whether it can reason: some always do, and Apple's
    /// models take no such setting here.
    var supportsThinking: Bool { cloud?.thinkingEffort != nil || LocalThinking.hasSwitch(self) }
}

enum HomeLogic {
    static let greeting = "What can I help with?"
    static let noModelSubtitle = "Choose a model to start"

    /// No model can answer, and that is known: the lists are in, or the local ones are (Apple's model is always listed), so
    /// a launch does not flash the start buttons while the cloud list still loads.
    static func needsStart(hasModel: Bool, hasLoaded: Bool, models: [ModelDescriptor]) -> Bool {
        !hasModel && (hasLoaded || models.contains { $0.source == .apple })
    }

    static func downloadTitle(_ entry: LocalModelEntry) -> String {
        guard let size = HubLogic.sizeText(entry.descriptor.sizeBytes) else { return "Download \(entry.descriptor.shortName)" }
        return "Download \(entry.descriptor.shortName) (\(size))"
    }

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
