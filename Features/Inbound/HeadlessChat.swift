import Foundation

@MainActor
struct HeadlessChat {
    let registry: ModelRegistry
    let models: ModelStore
    let presets: PresetStore
    var params: @MainActor () -> GenerationParams
    var system: @MainActor () -> String?
    var isOnline: @MainActor () async -> Bool

    /// What the intents use. Tests replace it with scripted engines.
    static var make: @MainActor () -> HeadlessChat = { HeadlessChat(state: .shared) }

    init(state: AppState) {
        registry = state.registry
        models = state.models
        presets = state.presets
        params = { state.settings.generationParams }
        system = { InstructionsLogic.effective(chat: nil, global: state.settings.systemPrompt) }
        isOnline = { await state.network.currentlyOnline() }
    }

    init(registry: ModelRegistry, models: ModelStore, presets: PresetStore,
         params: @escaping @MainActor () -> GenerationParams = { GenerationParams() },
         system: @escaping @MainActor () -> String? = { nil },
         isOnline: @escaping @MainActor () async -> Bool = { true }) {
        self.registry = registry
        self.models = models
        self.presets = presets
        self.params = params
        self.system = system
        self.isOnline = isOnline
    }

    /// The models that can answer now. The first call waits for the engines to list theirs.
    func usableModels() async -> [ModelDescriptor] {
        if !models.hasLoaded { await models.refresh() }
        return models.models.filter(\.isInstalled)
    }

    func run(presetID: String, choices: [String: String] = [:], text: String, modelID: String? = nil) async throws -> String {
        let text = try HeadlessLogic.cleaned(text)
        guard let preset = presets.preset(id: presetID) else { throw HeadlessError.unknownPreset }
        return try await ask(HeadlessLogic.prompt(preset: preset, choices: choices, text: text), modelID: modelID)
    }

    func ask(_ prompt: String, modelID: String? = nil) async throws -> String {
        let prompt = try HeadlessLogic.cleaned(prompt)
        let available = await usableModels()
        let model = try HeadlessLogic.resolve(
            requestedID: modelID, models: available, fallback: models.selected, isOnline: await isOnline())
        // Nobody can be asked here. Thrown as it is, because it says what to do.
        if let refusal = registry.refusal(model) { throw refusal }
        let answer: String
        do {
            let request = ModelRequest(
                prompt: ModelPrompt(system: system(), messages: [ModelMessage(role: .user, content: prompt)]), settings: params())
            answer = try await registry.model(for: model).text(for: request)
        } catch {
            throw HeadlessError.failed(model: model.shortName, reason: error.localizedDescription)
        }
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw HeadlessError.empty(model: model.shortName) }
        return trimmed
    }
}
