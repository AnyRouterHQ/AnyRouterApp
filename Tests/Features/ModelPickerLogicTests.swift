import Foundation
import Testing
@testable import AnyRouter

struct ModelPickerLogicTests {
    private func cloud(_ wire: String, name: String? = nil) -> ModelDescriptor {
        ModelDescriptor(id: "anyrouter/\(wire)", source: .anyrouter, displayName: name ?? wire, contextLength: nil,
                        capabilities: [.chat], sizeBytes: nil, isInstalled: true, summary: nil)
    }

    @Test func providerTitlesUseKnownBrandsOrCapitalizeTheSlug() {
        #expect(ModelPickerLogic.providerTitle("openai") == "OpenAI")
        #expect(ModelPickerLogic.providerTitle("x-ai") == "xAI")
        #expect(ModelPickerLogic.providerTitle("acme") == "Acme")
    }

    @Test func searchMatchesNameIdAndProviderButNotThePrefix() {
        #expect(ModelPickerLogic.matches(cloud("anthropic/claude-sonnet"), "anthropic"))
        #expect(ModelPickerLogic.matches(cloud("google/gemini-pro"), "GEMINI"))
        #expect(!ModelPickerLogic.matches(cloud("openai/gpt-5"), "anyrouter"))
    }

    private func onDevice(_ name: String, _ source: ModelSource) -> ModelDescriptor {
        ModelDescriptor(id: "\(source.rawValue)/\(name)", source: source, displayName: name, contextLength: nil,
                        capabilities: [.chat], sizeBytes: nil, isInstalled: true, summary: nil)
    }

    @Test func onDeviceListsTheSystemModelFirstAndNeverFiltersIt() {
        let models = [onDevice("Zeta", .gguf), onDevice("Apple Intelligence", .apple), onDevice("alpha", .mlx)]
        let all = ModelPickerLogic.onDevice(models, needle: "") { _ in true }
        #expect(all.system.map(\.displayName) == ["Apple Intelligence"])
        #expect(all.downloaded.map(\.displayName) == ["alpha", "Zeta"])

        let filtered = ModelPickerLogic.onDevice(models, needle: "") { _ in false }
        #expect(filtered.system.map(\.displayName) == ["Apple Intelligence"], "a filter is about downloads")
        #expect(filtered.downloaded.isEmpty)

        let searched = ModelPickerLogic.onDevice(models, needle: "zet") { _ in true }
        #expect(searched.system.isEmpty && searched.downloaded.map(\.displayName) == ["Zeta"], "a search finds by name")
    }
}
