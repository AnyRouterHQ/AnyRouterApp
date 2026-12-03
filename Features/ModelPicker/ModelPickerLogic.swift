import Foundation

enum ModelPickerLogic {
    private static let providerNames = [
        "openai": "OpenAI", "x-ai": "xAI", "deepseek": "DeepSeek", "meta-llama": "Meta Llama",
        "mistralai": "Mistral AI", "qwen": "Qwen", "google": "Google", "anthropic": "Anthropic",
    ]

    static func providerTitle(_ name: String) -> String {
        providerNames[name] ?? name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Matches the name, the short name or the provider-qualified id. The `anyrouter/` prefix is
    /// not searched, or every cloud model would match "anyrouter".
    static func matches(_ model: ModelDescriptor, _ needle: String) -> Bool {
        [model.displayName, model.shortName].contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            || model.wireID.range(of: needle, options: .caseInsensitive) != nil
    }
}
