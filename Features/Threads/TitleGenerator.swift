import Foundation

enum TitleGenerator {
    /// The cleaned title, or nil when the engine failed, was cancelled, or answered with nothing usable.
    @MainActor
    static func title(for plan: TitlePlan, registry: ModelRegistry) async -> String? {
        var params = GenerationParams()
        params.temperature = 0.2
        params.maxTokens = TitleLogic.maxTokens
        let request = ModelRequest(prompt: ModelPrompt(system: plan.system, messages: plan.messages), settings: params)
        guard let text = try? await registry.model(for: plan.model).text(for: request) else { return nil }
        return Task.isCancelled ? nil : TitleLogic.clean(text)
    }
}
