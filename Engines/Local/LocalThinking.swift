import Foundation

/// Which downloaded models follow the chat's Thinking switch. Their chat templates read `enable_thinking`; the template is
/// known only once the weights are loaded, so the menu goes by the family. Minico M2 and Inkling always think. Gemma 4 has
/// a formatter of its own with thinking off, and MLX renders its template without the switch.
enum LocalThinking {
    private static let families = ["qwen3", "lfm3", "minicpm5", "granite-4.2", "smollm3", "nanbeige4"]

    static func hasSwitch(_ model: ModelDescriptor) -> Bool {
        guard model.source == .gguf, model.capabilities.contains(.reasoning) else { return false }
        let id = model.id.lowercased()
        return families.contains { id.contains($0) }
    }
}
