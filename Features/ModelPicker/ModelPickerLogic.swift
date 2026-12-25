import Foundation

enum ModelPickerLogic {
    private static let providerNames = [
        "openai": "OpenAI", "x-ai": "xAI", "deepseek": "DeepSeek", "meta-llama": "Meta Llama",
        "mistralai": "Mistral AI", "qwen": "Qwen", "google": "Google", "anthropic": "Anthropic",
    ]

    static func providerTitle(_ name: String) -> String {
        providerNames[name] ?? name.prefix(1).uppercased() + name.dropFirst()
    }

    /// The On Device scope: Apple's model first, then the downloaded ones by name. The filters are about downloads, so
    /// `isKept` is asked of those only and Apple's model is never filtered out.
    static func onDevice(
        _ models: [ModelDescriptor], needle: String, isKept: (ModelDescriptor) -> Bool
    ) -> (system: [ModelDescriptor], downloaded: [ModelDescriptor]) {
        let found = needle.isEmpty ? models : models.filter { matches($0, needle) }
        let downloaded = found.filter { $0.source != .apple && isKept($0) }
        return (
            found.filter { $0.source == .apple },
            downloaded.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending })
    }

    /// Matches the name, the short name or the provider-qualified id. The `anyrouter/` prefix is
    /// not searched, or every cloud model would match "anyrouter".
    static func matches(_ model: ModelDescriptor, _ needle: String) -> Bool {
        [model.displayName, model.shortName].contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            || model.wireID.range(of: needle, options: .caseInsensitive) != nil
    }
}
