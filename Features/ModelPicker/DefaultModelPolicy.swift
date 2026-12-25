import Foundation

enum DefaultModelPolicy {
    static func resolve(saved: String?, models: [ModelDescriptor]) -> ModelDescriptor? {
        let usable = models.filter(\.isInstalled)
        if let saved, let match = usable.first(where: { $0.id == saved }) { return match }
        return usable.first { $0.id == ModelDescriptor.autoRouterID }
            ?? usable.first { $0.source == .apple && !OfflineLogic.needsNetwork($0) }
            ?? usable.first { $0.source == .gguf || $0.source == .mlx }
            ?? usable.first { $0.source == .anyrouter && $0.id != ModelDescriptor.byokRouterID }
            // Last: what a person writes leaves the device only when nothing on it can answer.
            ?? usable.first { $0.source == .apple }
    }

    static func fallbackNote(saved: String?, models: [ModelDescriptor]) -> String? {
        guard let saved else { return nil }
        let listed = models.first { $0.id == saved }
        if listed?.isInstalled == true { return nil }
        let name = listed?.shortName ?? (saved as NSString).lastPathComponent
        guard let fallback = resolve(saved: saved, models: models) else {
            return "Your default model, \(name), is not available. Choose another default."
        }
        return "Your default model, \(name), is not available. New chats use \(fallback.shortName)."
    }
}
