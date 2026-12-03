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
}
