import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// A preset's selected blank offers up to three fills; a tap fills it and moves to the next blank (issue 78).
@MainActor
struct PlaceholderFillChatTests {
    private func chat() async throws -> ChatViewModel {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(chunks: ["ok"]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        return ChatViewModel(thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
    }

    private let spanish = PromptPreset(id: "spanish-week", title: "Learn Spanish",
                                       prompt: "Plan a week for a [beginner, intermediate or advanced] learner, [30 minutes] a day.",
                                       category: .learn, symbol: "globe")

    @Test func aTapFillsTheBlankAndSelectsTheNextOne() async throws {
        let vm = try await chat()
        vm.usePreset(spanish)
        #expect(vm.placeholderChoices == ["beginner", "intermediate", "advanced"])

        vm.fillPlaceholder("intermediate")
        #expect(vm.input == "Plan a week for a intermediate learner, [30 minutes] a day.")
        #expect(vm.placeholderChoices == ["15 minutes", "30 minutes", "1 hour"], "the next blank is selected")

        vm.fillPlaceholder("1 hour")
        #expect(vm.input == "Plan a week for a intermediate learner, 1 hour a day.")
        #expect(vm.placeholder == nil)
        #expect(vm.placeholderChoices.isEmpty, "no blank left, no fills")
        vm.fillPlaceholder("ignored")
        #expect(vm.input == "Plan a week for a intermediate learner, 1 hour a day.", "nothing selected: a tap does nothing")
    }

    @Test func refillingTheComposerForgetsThePreset() async throws {
        let vm = try await chat()
        vm.usePreset(spanish)
        vm.fill("Something else")
        #expect(vm.placeholderPresetID == nil)
        #expect(vm.placeholderChoices.isEmpty)
    }
}
